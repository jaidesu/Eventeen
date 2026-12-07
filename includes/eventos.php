<?php
declare(strict_types=1);
require_once __DIR__ . '/../config.php';
require_once __DIR__ . '/email.php';

/**
 * Cancela ou encerra um evento, preservando inscrições e demais registros.
 * Devolve os dados do evento para a mensagem exibida e o aviso aos inscritos.
 */
function alterarSituacaoEvento(PDO $pdo, int $usuarioId, int $eventoId, string $acao): array
{
    if (!in_array($acao, ['cancelar', 'encerrar'], true)) {
        throw new DomainException('Não foi possível identificar a ação solicitada.');
    }

    $pdo->beginTransaction();
    try {
        $consulta = $pdo->prepare(
            'SELECT e.id, e.titulo, e.local, e.data_inicio, e.data_fim, e.valor_inscricao, e.status
             FROM eventos e
             WHERE e.id = :evento_id
               AND ' . organizadorEscopoEventoSql('e.id') . '
             FOR UPDATE'
        );
        $consulta->execute(['evento_id' => $eventoId, 'usuario_id' => $usuarioId]);
        $evento = $consulta->fetch();
        if (!$evento) {
            throw new DomainException('Evento não encontrado ou você não tem permissão para alterá-lo.');
        }
        if (!in_array($evento['status'], ['rascunho', 'publicado'], true)) {
            throw new DomainException('Este evento já foi cancelado ou encerrado.');
        }
        if ($acao === 'encerrar' && $evento['status'] !== 'publicado') {
            throw new DomainException('Somente eventos publicados podem ser encerrados.');
        }

        $evento['status'] = $acao === 'cancelar' ? 'cancelado' : 'encerrado';
        $pdo->prepare('UPDATE eventos SET status = :status WHERE id = :evento_id')
            ->execute(['status' => $evento['status'], 'evento_id' => $eventoId]);
        $pdo->commit();

        return $evento;
    } catch (Throwable $exception) {
        if ($pdo->inTransaction()) {
            $pdo->rollBack();
        }
        throw $exception;
    }
}

/**
 * Um evento com inscrições ativas não volta a rascunho: ele sumiria para quem já se inscreveu.
 */
function validarRetornoARascunho(PDO $pdo, int $eventoId, string $statusAtual, string $novoStatus): void
{
    if ($statusAtual !== 'publicado' || $novoStatus !== 'rascunho') {
        return;
    }
    $consulta = $pdo->prepare("SELECT COUNT(*) FROM inscricoes WHERE evento_id = :evento_id AND status = 'ativa'");
    $consulta->execute(['evento_id' => $eventoId]);
    if ((int) $consulta->fetchColumn() > 0) {
        throw new DomainException('Este evento já tem participantes inscritos e não pode voltar a rascunho. Se ele não for acontecer, use Cancelar na lista de eventos.');
    }
}

/**
 * Avisa por e-mail os inscritos de um evento cancelado que ainda não terminou.
 * Uma falha de envio não desfaz o cancelamento.
 *
 * @return array{inscritos: int, avisados: int}
 */
function notificarEventoCancelado(PDO $pdo, array $evento): array
{
    if (strtotime((string) $evento['data_fim']) < time()) {
        return ['inscritos' => 0, 'avisados' => 0];
    }
    $consulta = $pdo->prepare(
        "SELECT u.email
         FROM inscricoes i JOIN usuarios u ON u.id = i.usuario_id
         WHERE i.evento_id = :evento_id AND i.status = 'ativa'
         ORDER BY u.id"
    );
    $consulta->execute(['evento_id' => (int) $evento['id']]);
    $emails = $consulta->fetchAll(PDO::FETCH_COLUMN);
    if ($emails === []) {
        return ['inscritos' => 0, 'avisados' => 0];
    }

    $linhas = [
        'Olá.',
        '',
        'O evento "' . $evento['titulo'] . '", em que você está inscrito, foi cancelado pela organização.',
        '',
        'Estava previsto para: ' . formatPeriodo((string) $evento['data_inicio'], (string) $evento['data_fim']),
        'Local: ' . $evento['local'],
    ];
    if ((float) $evento['valor_inscricao'] > 0) {
        array_push($linhas, '', 'Se você já pagou a inscrição, fale com a organização do evento sobre a devolução do valor.');
    }
    array_push(
        $linhas,
        '',
        'Você não precisa fazer nada em relação à inscrição. Veja outros eventos em:',
        applicationBaseUrl() . '/eventos.php',
        '',
        'Equipe Eventeen'
    );

    return [
        'inscritos' => count($emails),
        'avisados' => enviarEmailColetivo($emails, 'Evento cancelado: ' . $evento['titulo'], implode("\n", $linhas)),
    ];
}

/** Mensagem exibida à organização depois de cancelar o evento. */
function mensagemEventoCancelado(array $evento, array $aviso): string
{
    $mensagem = 'Evento cancelado. Inscrições e demais registros foram preservados.';
    if ($aviso['inscritos'] === 0) {
        return $mensagem;
    }
    if ($aviso['avisados'] >= $aviso['inscritos']) {
        $mensagem .= $aviso['inscritos'] === 1
            ? ' O participante inscrito foi avisado por e-mail.'
            : " Os {$aviso['inscritos']} participantes inscritos foram avisados por e-mail.";
    } elseif ($aviso['avisados'] > 0) {
        $mensagem .= " O aviso por e-mail chegou a {$aviso['avisados']} de {$aviso['inscritos']} inscritos; avise os demais por outro meio.";
    } else {
        $mensagem .= ' Não foi possível avisar os inscritos por e-mail; avise-os por outro meio.';
    }
    if ((float) $evento['valor_inscricao'] > 0) {
        $mensagem .= ' Confira no Financeiro os pagamentos que precisam ser devolvidos.';
    }

    return $mensagem;
}
