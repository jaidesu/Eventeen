<?php
declare(strict_types=1);

// Servidor SMTP de mentira, usado para conferir o envio coletivo sem enviar nada de verdade.
if (($argv[1] ?? '') === '--smtp') {
    $servidor = stream_socket_server('tcp://127.0.0.1:0');
    echo parse_url('tcp://' . stream_socket_get_name($servidor, false), PHP_URL_PORT) . "\n";
    $conexao = stream_socket_accept($servidor, 15);
    if (!$conexao) {
        exit(1);
    }
    fwrite($conexao, "220 teste\r\n");
    $dados = false;
    while (($linha = fgets($conexao)) !== false) {
        echo $linha;
        $linha = rtrim($linha, "\r\n");
        if ($dados) {
            if ($linha === '.') {
                $dados = false;
                fwrite($conexao, "250 recebida\r\n");
            }
            continue;
        }
        if ($linha === 'DATA') {
            $dados = true;
            fwrite($conexao, "354 envie\r\n");
        } elseif ($linha === 'QUIT') {
            break;
        } else {
            fwrite($conexao, str_contains($linha, 'recusado') ? "550 caixa inexistente\r\n" : "250 ok\r\n");
        }
    }
    exit(0);
}

require __DIR__ . '/../config.php';
require __DIR__ . '/../includes/eventos.php';
require __DIR__ . '/../includes/inscricoes.php';

$usuarios = [];
$eventos = [];
$assertions = 0;
$assert = static function (bool $condicao, string $mensagem) use (&$assertions): void {
    $assertions++;
    if (!$condicao) {
        throw new RuntimeException($mensagem);
    }
};
$esperarRejeicao = static function (callable $acao, string $mensagem) use ($assert): void {
    try {
        $acao();
    } catch (DomainException $exception) {
        $assert(str_contains($exception->getMessage(), $mensagem), 'Motivo inesperado: ' . $exception->getMessage());
        return;
    }
    $assert(false, 'A operação deveria ter sido rejeitada: ' . $mensagem);
};

$enviarPorSmtpDeTeste = static function (array $destinatarios): array {
    $pipes = [];
    $processo = proc_open([PHP_BINARY, __FILE__, '--smtp'], [1 => ['pipe', 'w'], 2 => ['pipe', 'w']], $pipes);
    $porta = (int) fgets($pipes[1]);
    $resultado = null;
    try {
        $resultado = enviarEmailSmtp(
            ['host' => '127.0.0.1', 'porta' => $porta, 'seguranca' => 'nenhuma', 'tempo_limite' => 10],
            'nao-responda@example.invalid',
            $destinatarios,
            "Subject: Teste\r\n\r\nCorpo"
        );
    } catch (RuntimeException $exception) {
        $resultado = $exception->getMessage();
    }
    $conversa = stream_get_contents($pipes[1]);
    fclose($pipes[1]);
    fclose($pipes[2]);
    proc_close($processo);

    return [$resultado, $conversa];
};

try {
    $nonce = bin2hex(random_bytes(6));
    $inserirUsuario = $pdo->prepare(
        "INSERT INTO usuarios (nome, email, senha_hash, perfil) VALUES (:nome, :email, 'hash-de-teste', :perfil)"
    );
    foreach (['organizador' => 'organizador', 'intruso' => 'organizador', 'p1' => 'participante', 'p2' => 'participante', 'p3' => 'participante'] as $chave => $perfil) {
        $inserirUsuario->execute(['nome' => 'Usuário ' . $chave, 'email' => "eventos-{$chave}-{$nonce}@example.invalid", 'perfil' => $perfil]);
        $usuarios[$chave] = (int) $pdo->lastInsertId();
    }
    $org = $usuarios['organizador'];

    $criarEvento = static function (string $titulo, string $status, int $dias = 5) use ($pdo, $org, $nonce, &$eventos): int {
        $pdo->prepare(
            "INSERT INTO eventos (titulo, descricao, categoria, local, data_inicio, data_fim, capacidade, valor_inscricao, status)
             VALUES (:titulo, 'Evento de teste', 'Teste', 'Sala de teste', :inicio, :fim, 10, 25.00, :status)"
        )->execute([
            'titulo' => $titulo . ' ' . $nonce,
            'inicio' => date('Y-m-d H:i:00', strtotime("{$dias} days")),
            'fim' => date('Y-m-d H:i:00', strtotime("{$dias} days +2 hours")),
            'status' => $status,
        ]);
        $id = (int) $pdo->lastInsertId();
        $eventos[] = $id;
        $pdo->prepare('INSERT INTO evento_organizadores (evento_id, usuario_id) VALUES (:evento_id, :usuario_id)')
            ->execute(['evento_id' => $id, 'usuario_id' => $org]);

        return $id;
    };
    $statusDe = static function (int $eventoId) use ($pdo): string {
        $consulta = $pdo->prepare('SELECT status FROM eventos WHERE id = :id');
        $consulta->execute(['id' => $eventoId]);
        return (string) $consulta->fetchColumn();
    };

    $evento = $criarEvento('Evento a cancelar', 'publicado');
    foreach (['p1', 'p2', 'p3'] as $chave) {
        inscreverParticipante($pdo, $usuarios[$chave], $evento);
    }
    $consulta = $pdo->prepare('SELECT id FROM inscricoes WHERE usuario_id = :usuario_id AND evento_id = :evento_id');
    $consulta->execute(['usuario_id' => $usuarios['p3'], 'evento_id' => $evento]);
    $assert(cancelarInscricao($pdo, $usuarios['p3'], (int) $consulta->fetchColumn()), 'O participante 3 deveria conseguir cancelar a inscrição.');

    // Com inscrições ativas, o evento publicado não pode voltar a rascunho.
    $esperarRejeicao(static fn () => validarRetornoARascunho($pdo, $evento, 'publicado', 'rascunho'), 'não pode voltar a rascunho');
    validarRetornoARascunho($pdo, $evento, 'publicado', 'publicado');
    $vazio = $criarEvento('Evento sem inscritos', 'publicado');
    validarRetornoARascunho($pdo, $vazio, 'publicado', 'rascunho');

    // Permissão e ações inválidas.
    $esperarRejeicao(static fn () => alterarSituacaoEvento($pdo, $usuarios['intruso'], $evento, 'cancelar'), 'permissão');
    $esperarRejeicao(static fn () => alterarSituacaoEvento($pdo, $org, $evento, 'excluir'), 'identificar a ação');
    $rascunho = $criarEvento('Evento em rascunho', 'rascunho');
    $esperarRejeicao(static fn () => alterarSituacaoEvento($pdo, $org, $rascunho, 'encerrar'), 'Somente eventos publicados');

    // Cancelamento: as inscrições são preservadas e não há mais o que cancelar ou em que se inscrever.
    $dados = alterarSituacaoEvento($pdo, $org, $evento, 'cancelar');
    $assert($statusDe($evento) === 'cancelado' && $dados['status'] === 'cancelado', 'O evento não foi cancelado.');
    $esperarRejeicao(static fn () => alterarSituacaoEvento($pdo, $org, $evento, 'cancelar'), 'já foi cancelado ou encerrado');
    $consulta = $pdo->prepare("SELECT COUNT(*) FROM inscricoes WHERE evento_id = :id AND status = 'ativa'");
    $consulta->execute(['id' => $evento]);
    $assert((int) $consulta->fetchColumn() === 2, 'O cancelamento do evento deveria preservar as inscrições.');
    $consulta = $pdo->prepare('SELECT id FROM inscricoes WHERE usuario_id = :usuario_id AND evento_id = :evento_id');
    $consulta->execute(['usuario_id' => $usuarios['p1'], 'evento_id' => $evento]);
    $assert(!cancelarInscricao($pdo, $usuarios['p1'], (int) $consulta->fetchColumn()), 'A inscrição de um evento cancelado não deveria ser cancelada.');
    $esperarRejeicao(static fn () => inscreverParticipante($pdo, $usuarios['p3'], $evento), 'não está mais aceitando');

    // Encerramento.
    alterarSituacaoEvento($pdo, $org, $vazio, 'encerrar');
    $assert($statusDe($vazio) === 'encerrado', 'O evento não foi encerrado.');

    // Aviso por e-mail somente a quem está com a inscrição ativa, com os endereços ocultos entre si.
    if (appConfig('email')['transporte'] === 'arquivo') {
        $pasta = appPastaDados('emails');
        $antes = glob($pasta . '/*.eml') ?: [];
        $aviso = notificarEventoCancelado($pdo, $dados);
        $novos = array_values(array_diff(glob($pasta . '/*.eml') ?: [], $antes));
        $conteudo = implode("\n", array_map('file_get_contents', $novos));
        array_map('unlink', $novos);
        $assert($aviso === ['inscritos' => 2, 'avisados' => 2], 'Os dois inscritos deveriam ser avisados.');
        $assert(count($novos) === 1, 'Um único e-mail deveria atender ao grupo.');
        $assert(preg_match('/^Bcc: .*eventos-p1-.*eventos-p2-/m', $conteudo) === 1, 'Os inscritos deveriam estar em cópia oculta.');
        $assert(str_contains($conteudo, 'To: undisclosed-recipients:;') && !str_contains($conteudo, 'eventos-p3-'), 'O aviso expôs endereços ou incluiu inscrição cancelada.');
        $corpo = (string) base64_decode((string) preg_replace('/^.*?\r\n\r\n/s', '', $conteudo));
        $assert(str_contains($corpo, (string) $dados['titulo']) && str_contains($corpo, 'devolução do valor'), 'O aviso deveria citar o evento e a devolução do valor pago.');

        $passado = ['data_fim' => date('Y-m-d H:i:s', time() - 60)] + $dados;
        $assert(notificarEventoCancelado($pdo, $passado)['avisados'] === 0, 'Um evento que já terminou não deveria gerar aviso.');
    } else {
        echo "Aviso: o conteúdo do e-mail só é conferido com o transporte 'arquivo'.\n";
    }

    $assert(str_contains(mensagemEventoCancelado($dados, ['inscritos' => 2, 'avisados' => 2]), 'foram avisados'), 'A mensagem deveria confirmar o aviso.');
    $assert(str_contains(mensagemEventoCancelado($dados, ['inscritos' => 2, 'avisados' => 0]), 'Não foi possível avisar'), 'A mensagem deveria informar a falha do aviso.');
    $assert(!str_contains(mensagemEventoCancelado($dados, ['inscritos' => 0, 'avisados' => 0]), 'avis'), 'Sem inscritos, a mensagem não deveria falar em aviso.');

    // SMTP: um endereço recusado não impede a entrega aos demais.
    [$aceitos, $conversa] = $enviarPorSmtpDeTeste(['a@example.invalid', 'recusado@example.invalid', 'b@example.invalid']);
    $assert($aceitos === 2, 'Dois destinatários deveriam ser aceitos; resultado: ' . $aceitos);
    $assert(substr_count($conversa, 'RCPT TO:') === 3 && str_contains($conversa, 'Corpo'), 'A mensagem não foi entregue ao servidor SMTP.');
    [$falha, $conversa] = $enviarPorSmtpDeTeste(['recusado@example.invalid']);
    $assert(is_string($falha) && str_contains($falha, 'nenhum destinatário aceito') && !str_contains($conversa, 'DATA'), 'Sem destinatário aceito, o envio deveria falhar.');

    echo "OK: {$assertions} verificações de cancelamento e encerramento de eventos e aviso aos inscritos.\n";
} finally {
    foreach ($eventos as $eventoId) {
        $pdo->prepare('DELETE FROM eventos WHERE id = :id')->execute(['id' => $eventoId]);
    }
    foreach ($usuarios as $usuarioId) {
        $pdo->prepare('DELETE FROM usuarios WHERE id = :id')->execute(['id' => $usuarioId]);
    }
}
