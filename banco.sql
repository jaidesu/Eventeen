-- Estrutura do banco do Eventeen: cria as tabelas e atualiza bancos de versões anteriores.
-- Importe dentro do banco já criado; pode ser executado mais de uma vez sem perder dados.
-- Os dados de exemplo ficam em banco-demo.sql, que não deve ser importado em produção.
SET NAMES utf8mb4;

CREATE TABLE IF NOT EXISTS usuarios (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    nome VARCHAR(150) NOT NULL,
    email VARCHAR(190) NOT NULL,
    matricula VARCHAR(40) NULL,
    senha_hash VARCHAR(255) NOT NULL,
    perfil ENUM('participante', 'organizador', 'administrador') NOT NULL DEFAULT 'participante',
    criado_em TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    atualizado_em TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    UNIQUE KEY uq_usuarios_email (email),
    UNIQUE KEY uq_usuarios_matricula (matricula)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS eventos (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    titulo VARCHAR(180) NOT NULL,
    descricao TEXT NOT NULL,
    categoria VARCHAR(80) NOT NULL,
    local VARCHAR(180) NOT NULL,
    data_inicio DATETIME NOT NULL,
    data_fim DATETIME NOT NULL,
    capacidade INT UNSIGNED NULL,
    valor_inscricao DECIMAL(12,2) NOT NULL DEFAULT 0.00,
    status ENUM('rascunho', 'publicado', 'cancelado', 'encerrado') NOT NULL DEFAULT 'publicado',
    criado_em TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    atualizado_em TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    KEY idx_eventos_status_data (status, data_inicio),
    KEY idx_eventos_categoria (categoria)
) ENGINE=InnoDB;

ALTER TABLE eventos
    MODIFY status ENUM('rascunho', 'publicado', 'cancelado', 'encerrado') NOT NULL DEFAULT 'publicado';

-- Atualização de bancos criados por versões anteriores (compatível com MySQL e MariaDB).
SET @existe := (SELECT COUNT(*) FROM information_schema.COLUMNS
                WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'eventos' AND COLUMN_NAME = 'valor_inscricao');
SET @ddl := IF(@existe = 0,
    'ALTER TABLE eventos ADD COLUMN valor_inscricao DECIMAL(12,2) NOT NULL DEFAULT 0.00 AFTER capacidade',
    'DO 0');
PREPARE comando FROM @ddl;
EXECUTE comando;
DEALLOCATE PREPARE comando;

CREATE TABLE IF NOT EXISTS evento_organizadores (
    evento_id BIGINT UNSIGNED NOT NULL,
    usuario_id BIGINT UNSIGNED NOT NULL,
    PRIMARY KEY (evento_id, usuario_id),
    KEY idx_evento_organizadores_usuario (usuario_id),
    CONSTRAINT fk_evento_organizadores_evento
        FOREIGN KEY (evento_id) REFERENCES eventos (id) ON DELETE CASCADE,
    CONSTRAINT fk_evento_organizadores_usuario
        FOREIGN KEY (usuario_id) REFERENCES usuarios (id) ON DELETE RESTRICT
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS inscricoes (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    usuario_id BIGINT UNSIGNED NOT NULL,
    evento_id BIGINT UNSIGNED NOT NULL,
    status ENUM('ativa', 'cancelada') NOT NULL DEFAULT 'ativa',
    inscrito_em TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    atualizado_em TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    UNIQUE KEY uq_inscricoes_usuario_evento (usuario_id, evento_id),
    KEY idx_inscricoes_evento_status (evento_id, status),
    KEY idx_inscricoes_usuario_status (usuario_id, status),
    CONSTRAINT fk_inscricoes_usuario
        FOREIGN KEY (usuario_id) REFERENCES usuarios (id) ON DELETE CASCADE,
    CONSTRAINT fk_inscricoes_evento
        FOREIGN KEY (evento_id) REFERENCES eventos (id) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS palestrantes (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    evento_id BIGINT UNSIGNED NOT NULL,
    nome VARCHAR(150) NOT NULL,
    email VARCHAR(190) NULL,
    bio TEXT NULL,
    criado_em TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    atualizado_em TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    UNIQUE KEY uq_palestrantes_id_evento (id, evento_id),
    KEY idx_palestrantes_evento_nome (evento_id, nome),
    CONSTRAINT fk_palestrantes_evento
        FOREIGN KEY (evento_id) REFERENCES eventos (id) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS espacos (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    evento_id BIGINT UNSIGNED NOT NULL,
    nome VARCHAR(120) NOT NULL,
    capacidade INT UNSIGNED NOT NULL,
    recursos VARCHAR(500) NULL,
    criado_em TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    atualizado_em TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    UNIQUE KEY uq_espacos_id_evento (id, evento_id),
    KEY idx_espacos_evento_nome (evento_id, nome),
    CONSTRAINT fk_espacos_evento
        FOREIGN KEY (evento_id) REFERENCES eventos (id) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS atividades (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    evento_id BIGINT UNSIGNED NOT NULL,
    espaco_id BIGINT UNSIGNED NOT NULL,
    titulo VARCHAR(180) NOT NULL,
    descricao TEXT NULL,
    tipo VARCHAR(80) NOT NULL,
    inicio DATETIME NOT NULL,
    fim DATETIME NOT NULL,
    capacidade INT UNSIGNED NOT NULL,
    criado_em TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    atualizado_em TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    UNIQUE KEY uq_atividades_id_evento (id, evento_id),
    KEY idx_atividades_evento_inicio (evento_id, inicio),
    KEY idx_atividades_espaco_horario (espaco_id, inicio, fim),
    CONSTRAINT fk_atividades_evento
        FOREIGN KEY (evento_id) REFERENCES eventos (id) ON DELETE CASCADE,
    CONSTRAINT fk_atividades_espaco_evento
        FOREIGN KEY (espaco_id, evento_id) REFERENCES espacos (id, evento_id) ON DELETE RESTRICT
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS atividade_palestrantes (
    atividade_id BIGINT UNSIGNED NOT NULL,
    palestrante_id BIGINT UNSIGNED NOT NULL,
    evento_id BIGINT UNSIGNED NOT NULL,
    PRIMARY KEY (atividade_id, palestrante_id),
    KEY idx_atividade_palestrantes_palestrante (palestrante_id, evento_id),
    CONSTRAINT fk_atividade_palestrantes_atividade
        FOREIGN KEY (atividade_id, evento_id) REFERENCES atividades (id, evento_id) ON DELETE CASCADE,
    CONSTRAINT fk_atividade_palestrantes_palestrante
        FOREIGN KEY (palestrante_id, evento_id) REFERENCES palestrantes (id, evento_id) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS presencas_atividades (
    atividade_id BIGINT UNSIGNED NOT NULL,
    evento_id BIGINT UNSIGNED NOT NULL,
    usuario_id BIGINT UNSIGNED NOT NULL,
    confirmado_em TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (atividade_id, usuario_id),
    KEY idx_presencas_atividades_usuario_evento (usuario_id, evento_id, confirmado_em),
    CONSTRAINT fk_presencas_atividades_atividade
        FOREIGN KEY (atividade_id, evento_id) REFERENCES atividades (id, evento_id) ON DELETE CASCADE,
    CONSTRAINT fk_presencas_atividades_inscricao
        FOREIGN KEY (usuario_id, evento_id) REFERENCES inscricoes (usuario_id, evento_id) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS parceiros (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    criado_por BIGINT UNSIGNED NOT NULL,
    nome VARCHAR(150) NOT NULL,
    email VARCHAR(190) NULL,
    telefone VARCHAR(40) NULL,
    criado_em TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    atualizado_em TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    UNIQUE KEY uq_parceiros_criador_email (criado_por, email),
    KEY idx_parceiros_criador_nome (criado_por, nome),
    CONSTRAINT fk_parceiros_criador
        FOREIGN KEY (criado_por) REFERENCES usuarios (id) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS patrocinios (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    evento_id BIGINT UNSIGNED NOT NULL,
    parceiro_id BIGINT UNSIGNED NOT NULL,
    tipo_apoio ENUM('financeiro', 'material', 'institucional') NOT NULL DEFAULT 'financeiro',
    cota VARCHAR(80) NOT NULL,
    descricao_apoio VARCHAR(500) NULL,
    contrapartida VARCHAR(500) NULL,
    valor DECIMAL(12,2) NULL,
    status ENUM('negociacao', 'confirmado', 'cancelado') NOT NULL DEFAULT 'negociacao',
    criado_em TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    atualizado_em TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    KEY idx_patrocinios_evento_status (evento_id, status),
    KEY idx_patrocinios_parceiro (parceiro_id),
    CONSTRAINT fk_patrocinios_evento
        FOREIGN KEY (evento_id) REFERENCES eventos (id) ON DELETE CASCADE,
    CONSTRAINT fk_patrocinios_parceiro
        FOREIGN KEY (parceiro_id) REFERENCES parceiros (id) ON DELETE RESTRICT
) ENGINE=InnoDB;

SET @existe := (SELECT COUNT(*) FROM information_schema.COLUMNS
                WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'patrocinios' AND COLUMN_NAME = 'tipo_apoio');
SET @ddl := IF(@existe = 0,
    'ALTER TABLE patrocinios ADD COLUMN tipo_apoio ENUM(''financeiro'', ''material'', ''institucional'') NOT NULL DEFAULT ''financeiro'' AFTER parceiro_id, ADD COLUMN descricao_apoio VARCHAR(500) NULL AFTER cota',
    'DO 0');
PREPARE comando FROM @ddl;
EXECUTE comando;
DEALLOCATE PREPARE comando;

ALTER TABLE patrocinios MODIFY valor DECIMAL(12,2) NULL;

CREATE TABLE IF NOT EXISTS financeiro_lancamentos (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    criado_por BIGINT UNSIGNED NOT NULL,
    patrocinio_id BIGINT UNSIGNED NULL,
    descricao VARCHAR(180) NOT NULL,
    tipo ENUM('entrada', 'despesa') NOT NULL,
    valor DECIMAL(12,2) NOT NULL,
    data_movimentacao DATE NOT NULL,
    status ENUM('pendente', 'realizado', 'cancelado') NOT NULL DEFAULT 'pendente',
    criado_em TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    atualizado_em TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    KEY idx_financeiro_criador_status (criado_por, status),
    KEY idx_financeiro_patrocinio (patrocinio_id),
    CONSTRAINT fk_financeiro_criador
        FOREIGN KEY (criado_por) REFERENCES usuarios (id) ON DELETE RESTRICT,
    CONSTRAINT fk_financeiro_patrocinio
        FOREIGN KEY (patrocinio_id) REFERENCES patrocinios (id) ON DELETE RESTRICT
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS financeiro_rateios (
    lancamento_id BIGINT UNSIGNED NOT NULL,
    evento_id BIGINT UNSIGNED NOT NULL,
    valor DECIMAL(12,2) NOT NULL,
    PRIMARY KEY (lancamento_id, evento_id),
    KEY idx_financeiro_rateios_evento (evento_id),
    CONSTRAINT fk_financeiro_rateios_lancamento
        FOREIGN KEY (lancamento_id) REFERENCES financeiro_lancamentos (id) ON DELETE CASCADE,
    CONSTRAINT fk_financeiro_rateios_evento
        FOREIGN KEY (evento_id) REFERENCES eventos (id) ON DELETE RESTRICT
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS certificados (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    atividade_id BIGINT UNSIGNED NOT NULL,
    usuario_id BIGINT UNSIGNED NOT NULL,
    evento_id BIGINT UNSIGNED NOT NULL,
    codigo_validacao CHAR(16) NOT NULL,
    carga_horaria DECIMAL(5,2) NOT NULL,
    participante_nome VARCHAR(150) NOT NULL,
    atividade_titulo VARCHAR(180) NOT NULL,
    atividade_tipo VARCHAR(80) NOT NULL,
    atividade_inicio DATETIME NOT NULL,
    atividade_fim DATETIME NOT NULL,
    evento_titulo VARCHAR(180) NOT NULL,
    evento_local VARCHAR(180) NOT NULL,
    emitido_em TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    UNIQUE KEY uq_certificados_presenca (atividade_id, usuario_id),
    UNIQUE KEY uq_certificados_codigo (codigo_validacao),
    KEY idx_certificados_usuario (usuario_id, emitido_em),
    KEY idx_certificados_evento (evento_id),
    CONSTRAINT fk_certificados_presenca
        FOREIGN KEY (atividade_id, usuario_id) REFERENCES presencas_atividades (atividade_id, usuario_id) ON DELETE RESTRICT,
    CONSTRAINT fk_certificados_evento
        FOREIGN KEY (evento_id) REFERENCES eventos (id) ON DELETE RESTRICT
) ENGINE=InnoDB;

-- O certificado guarda os dados do momento da emissão, para não mudar quando a conta,
-- a atividade ou o evento forem editados. Bancos anteriores são preenchidos com os dados atuais.
SET @existe := (SELECT COUNT(*) FROM information_schema.COLUMNS
                WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'certificados' AND COLUMN_NAME = 'participante_nome');
SET @ddl := IF(@existe = 0,
    'ALTER TABLE certificados
        ADD COLUMN participante_nome VARCHAR(150) NULL AFTER carga_horaria,
        ADD COLUMN atividade_titulo VARCHAR(180) NULL AFTER participante_nome,
        ADD COLUMN atividade_tipo VARCHAR(80) NULL AFTER atividade_titulo,
        ADD COLUMN atividade_inicio DATETIME NULL AFTER atividade_tipo,
        ADD COLUMN atividade_fim DATETIME NULL AFTER atividade_inicio,
        ADD COLUMN evento_titulo VARCHAR(180) NULL AFTER atividade_fim,
        ADD COLUMN evento_local VARCHAR(180) NULL AFTER evento_titulo',
    'DO 0');
PREPARE comando FROM @ddl;
EXECUTE comando;
DEALLOCATE PREPARE comando;

UPDATE certificados c
JOIN usuarios u ON u.id = c.usuario_id
JOIN atividades a ON a.id = c.atividade_id
JOIN eventos e ON e.id = c.evento_id
SET c.participante_nome = u.nome,
    c.atividade_titulo = a.titulo,
    c.atividade_tipo = a.tipo,
    c.atividade_inicio = a.inicio,
    c.atividade_fim = a.fim,
    c.evento_titulo = e.titulo,
    c.evento_local = e.local
WHERE c.participante_nome IS NULL;

ALTER TABLE certificados
    MODIFY participante_nome VARCHAR(150) NOT NULL,
    MODIFY atividade_titulo VARCHAR(180) NOT NULL,
    MODIFY atividade_tipo VARCHAR(80) NOT NULL,
    MODIFY atividade_inicio DATETIME NOT NULL,
    MODIFY atividade_fim DATETIME NOT NULL,
    MODIFY evento_titulo VARCHAR(180) NOT NULL,
    MODIFY evento_local VARCHAR(180) NOT NULL;

-- Cada inscrição tem no máximo um pagamento vigente (pendente ou confirmado). Os estornados
-- permanecem no histórico: a coluna gerada inscricao_vigente fica nula e não entra na chave única.
CREATE TABLE IF NOT EXISTS pagamentos_inscricoes (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    inscricao_id BIGINT UNSIGNED NOT NULL,
    registrado_por BIGINT UNSIGNED NOT NULL,
    valor DECIMAL(12,2) NOT NULL,
    forma_pagamento ENUM('pix', 'dinheiro', 'cartao', 'transferencia', 'boleto') NOT NULL,
    status ENUM('pendente', 'confirmado', 'estornado') NOT NULL DEFAULT 'pendente',
    data_pagamento DATE NULL,
    data_estorno DATE NULL,
    inscricao_vigente BIGINT UNSIGNED AS (IF(status = 'estornado', NULL, inscricao_id)) STORED,
    criado_em TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    atualizado_em TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    UNIQUE KEY uq_pagamentos_vigente (inscricao_vigente),
    KEY idx_pagamentos_inscricao (inscricao_id),
    KEY idx_pagamentos_status (status),
    CONSTRAINT fk_pagamentos_inscricao
        FOREIGN KEY (inscricao_id) REFERENCES inscricoes (id) ON DELETE RESTRICT,
    CONSTRAINT fk_pagamentos_registrado_por
        FOREIGN KEY (registrado_por) REFERENCES usuarios (id) ON DELETE RESTRICT
) ENGINE=InnoDB;

SET @existe := (SELECT COUNT(*) FROM information_schema.COLUMNS
                WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'pagamentos_inscricoes' AND COLUMN_NAME = 'inscricao_vigente');
SET @ddl := IF(@existe = 0,
    'ALTER TABLE pagamentos_inscricoes
        ADD COLUMN inscricao_vigente BIGINT UNSIGNED AS (IF(status = ''estornado'', NULL, inscricao_id)) STORED AFTER data_estorno,
        ADD KEY idx_pagamentos_inscricao (inscricao_id),
        ADD UNIQUE KEY uq_pagamentos_vigente (inscricao_vigente)',
    'DO 0');
PREPARE comando FROM @ddl;
EXECUTE comando;
DEALLOCATE PREPARE comando;

SET @existe := (SELECT COUNT(*) FROM information_schema.STATISTICS
                WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'pagamentos_inscricoes' AND INDEX_NAME = 'uq_pagamentos_inscricao');
SET @ddl := IF(@existe > 0,
    'ALTER TABLE pagamentos_inscricoes DROP INDEX uq_pagamentos_inscricao',
    'DO 0');
PREPARE comando FROM @ddl;
EXECUTE comando;
DEALLOCATE PREPARE comando;

-- Segurança de acesso: limite de tentativas de login, de pedidos de recuperação
-- de senha e de códigos de organizador incorretos (por e-mail e por endereço IP).
CREATE TABLE IF NOT EXISTS tentativas_acesso (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    tipo ENUM('login', 'recuperacao', 'organizador') NOT NULL,
    email VARCHAR(190) NOT NULL,
    ip VARCHAR(45) NOT NULL,
    criado_em DATETIME NOT NULL,
    PRIMARY KEY (id),
    KEY idx_tentativas_email (tipo, email, criado_em),
    KEY idx_tentativas_ip (tipo, ip, criado_em),
    KEY idx_tentativas_data (criado_em)
) ENGINE=InnoDB;

ALTER TABLE tentativas_acesso
    MODIFY tipo ENUM('login', 'recuperacao', 'organizador') NOT NULL;

-- Links de redefinição de senha: guarda apenas o hash do código enviado por e-mail.
CREATE TABLE IF NOT EXISTS redefinicoes_senha (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    usuario_id BIGINT UNSIGNED NOT NULL,
    token_hash CHAR(64) NOT NULL,
    expira_em DATETIME NOT NULL,
    usado_em DATETIME NULL,
    criado_em DATETIME NOT NULL,
    PRIMARY KEY (id),
    UNIQUE KEY uq_redefinicoes_token (token_hash),
    KEY idx_redefinicoes_usuario (usuario_id),
    CONSTRAINT fk_redefinicoes_usuario
        FOREIGN KEY (usuario_id) REFERENCES usuarios (id) ON DELETE CASCADE
) ENGINE=InnoDB;
