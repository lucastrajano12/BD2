-- =============================================================
-- SQL QUEST — O ATAQUE AO REINO DOS DADOS
-- Banco de Dados II | MySQL 8.0
-- Recuperação do banco da Guilda dos Aventureiros após o ataque
-- do NullMaster. As etapas DEVEM ser executadas na ordem abaixo,
-- pois cada uma depende do estado deixado pela anterior.
-- =============================================================

-- -------------------------------------------------------------
-- PREPARAÇÃO DO AMBIENTE (script DDL fornecido pelo professor)
-- -------------------------------------------------------------
DROP DATABASE IF EXISTS sql_quest;
CREATE DATABASE sql_quest;
USE sql_quest;

CREATE TABLE jogadores (
    id INT PRIMARY KEY AUTO_INCREMENT,
    nome VARCHAR(100) NOT NULL,
    classe VARCHAR(50) NOT NULL,
    nivel INT NOT NULL,
    moedas INT NOT NULL DEFAULT 0,
    pontos INT NOT NULL,
    guilda VARCHAR(50),
    bonus INT,
    status_jogador VARCHAR(30) NOT NULL,
    classificacao VARCHAR(30)
);

INSERT INTO jogadores
(nome, classe, nivel, moedas, pontos, guilda, bonus, status_jogador)
VALUES
('Arthas', 'Guerreiro', 18, 950, 7200, 'Dragões', 500, 'ATIVO'),
('Luna', 'Maga', 22, 1500, 9800, 'Fênix', NULL, 'ATIVO'),
('Thorim', 'Guerreiro', 15, 450, 5100, 'Dragões', 300, 'ATIVO'),
('Nyx', 'Assassina', 26, 2100, 12500, 'Sombras', NULL, 'ATIVO'),
('Eldrin', 'Mago', 12, 300, 3900, 'Fênix', 200, 'ATIVO'),
('Kael', 'Arqueiro', 20, 1100, 8300, 'Dragões', NULL, 'ATIVO'),
('Morgana', 'Maga', 30, 3200, 16000, 'Sombras', 1000, 'ATIVO'),
('Ragnar', 'Guerreiro', 8, 150, 1800, 'Dragões', NULL, 'INATIVO'),
('Lyra', 'Arqueira', 17, 700, 6500, 'Fênix', 400, 'ATIVO'),
('Draven', 'Assassino', 25, 1800, 11200, 'Sombras', 700, 'ATIVO'),
('Orion', 'Mago', 6, 80, 900, NULL, NULL, 'INATIVO'),
('Freya', 'Guerreira', 21, 1300, 8900, 'Dragões', 600, 'ATIVO');

-- O MySQL Workbench bloqueia UPDATE/DELETE sem chave no WHERE
-- (modo "safe updates"). Desativamos apenas nesta sessão.
SET SQL_SAFE_UPDATES = 0;

-- Estado inicial (antes da recuperação)
SELECT * FROM jogadores;


-- =============================================================
-- PRIMEIRO PROBLEMA — A CLASSIFICAÇÃO DOS AVENTUREIROS
-- Reconstruir a classificação de todos os jogadores a partir
-- dos pontos, usando CASE (estrutura condicional).
-- As faixas são avaliadas da maior para a menor, então cada
-- jogador cai na primeira condição verdadeira.
-- =============================================================
UPDATE jogadores
SET classificacao = CASE
        WHEN pontos >= 12000 THEN 'LENDÁRIO'
        WHEN pontos >= 8000  THEN 'ELITE'
        WHEN pontos >= 5000  THEN 'VETERANO'
        ELSE 'APRENDIZ'
    END;

-- Conferência: nenhum jogador pode ficar sem classificação (esperado: 0)
SELECT COUNT(*) AS sem_classificacao
FROM jogadores
WHERE classificacao IS NULL;


-- =============================================================
-- SEGUNDO PROBLEMA — OS BÔNUS DESAPARECIDOS
-- NULL em bonus significa "sem bônus", então vira 0.
-- Uso de COALESCE (função que substitui valores nulos).
-- =============================================================
UPDATE jogadores
SET bonus = COALESCE(bonus, 0)
WHERE bonus IS NULL;

-- Conferência: nenhum bonus NULL (esperado: 0)
SELECT COUNT(*) AS bonus_nulos
FROM jogadores
WHERE bonus IS NULL;


-- =============================================================
-- TERCEIRO PROBLEMA — RECOMPENSA DOS JOGADORES ACIMA DA MÉDIA
-- +250 moedas para quem tem pontos acima da média geral.
-- A média é calculada pela própria consulta (subconsulta), sem
-- valor digitado manualmente.
--
-- Observação técnica: o MySQL não permite que um UPDATE leia a
-- mesma tabela em uma subconsulta do WHERE (erro 1093). Por isso
-- a subconsulta é usada como tabela derivada (media_geral), que
-- o MySQL materializa antes de executar a atualização.
-- =============================================================

-- Consulta de apoio: média atual e quem será recompensado
SELECT AVG(pontos) AS media_pontos FROM jogadores;

SELECT id, nome, pontos
FROM jogadores
WHERE pontos > (SELECT AVG(pontos) FROM jogadores);

-- Atualização
UPDATE jogadores j
INNER JOIN (
    SELECT AVG(pontos) AS media
    FROM jogadores
) AS media_geral
    ON j.pontos > media_geral.media
SET j.moedas = j.moedas + 250;


-- =============================================================
-- QUARTA ETAPA — A GUERRA DAS GUILDAS
-- 1) agrupar por guilda (ignorando quem não tem guilda);
-- 2) calcular a média de pontos de cada guilda;
-- 3) filtrar com HAVING (condição aplicada após o agrupamento)
--    as guildas com média > 7000;
-- 4) dar +300 moedas a todos os integrantes dessas guildas.
-- =============================================================

-- Consulta de apoio: média por guilda e guildas vencedoras
SELECT guilda, COUNT(*) AS integrantes, AVG(pontos) AS media_pontos
FROM jogadores
WHERE guilda IS NOT NULL
GROUP BY guilda
ORDER BY media_pontos DESC;

SELECT guilda, AVG(pontos) AS media_pontos
FROM jogadores
WHERE guilda IS NOT NULL
GROUP BY guilda
HAVING AVG(pontos) > 7000;

-- Atualização
UPDATE jogadores j
INNER JOIN (
    SELECT guilda
    FROM jogadores
    WHERE guilda IS NOT NULL
    GROUP BY guilda
    HAVING AVG(pontos) > 7000
) AS guildas_vencedoras
    ON j.guilda = guildas_vencedoras.guilda
SET j.moedas = j.moedas + 300;


-- =============================================================
-- QUINTA ETAPA — O CONSELHO DOS CAMPEÕES
-- Os 3 jogadores com mais pontos recebem +1 nível.
-- ORDER BY pontos DESC + LIMIT 3 garante exatamente 3 registros.
-- =============================================================

-- Consulta de apoio: quem são os três campeões
SELECT id, nome, pontos, nivel
FROM jogadores
ORDER BY pontos DESC
LIMIT 3;

-- Atualização (deve afetar exatamente 3 linhas)
UPDATE jogadores
SET nivel = nivel + 1
ORDER BY pontos DESC
LIMIT 3;


-- =============================================================
-- SEXTA ETAPA — O TREINAMENTO EMERGENCIAL
-- Jogadores ATIVOS com nível < 18 NO ESTADO ATUAL (já depois
-- da promoção dos campeões) recebem +2 níveis.
-- Primeiro a consulta de conferência, depois a atualização.
-- =============================================================

-- Conferência: quem será afetado (esperado: Thorim, Eldrin e Lyra)
SELECT id, nome, nivel, status_jogador
FROM jogadores
WHERE status_jogador = 'ATIVO'
  AND nivel < 18;

-- Atualização
UPDATE jogadores
SET nivel = nivel + 2
WHERE status_jogador = 'ATIVO'
  AND nivel < 18;


-- =============================================================
-- SÉTIMA ETAPA — OS ESPIÕES DE NULLMASTER
-- Remover jogadores INATIVOS com menos de 2000 pontos.
-- Primeiro a consulta com os MESMOS critérios, depois o DELETE.
-- =============================================================

-- Conferência: quem será removido (esperado: Ragnar e Orion)
SELECT id, nome, pontos, status_jogador
FROM jogadores
WHERE status_jogador = 'INATIVO'
  AND pontos < 2000;

-- Exclusão
DELETE FROM jogadores
WHERE status_jogador = 'INATIVO'
  AND pontos < 2000;


-- =============================================================
-- AUDITORIA FINAL DO REINO
-- =============================================================
SELECT
    id,
    nome,
    nivel,
    moedas,
    pontos,
    guilda,
    bonus,
    status_jogador,
    classificacao
FROM jogadores
ORDER BY pontos DESC;

-- -------------------------------------------------------------
-- VALIDAÇÃO FINAL
-- -------------------------------------------------------------
-- 1) Devem existir exatamente 10 jogadores
SELECT COUNT(*) AS total_jogadores FROM jogadores;

-- 2) Nenhum bônus NULL (esperado: 0)
SELECT COUNT(*) AS bonus_nulos FROM jogadores WHERE bonus IS NULL;

-- 3) Únicos LENDÁRIOS: Morgana e Nyx
SELECT nome FROM jogadores WHERE classificacao = 'LENDÁRIO';

-- 4) Morgana: nível 31 e 3750 moedas
SELECT nome, nivel, moedas FROM jogadores WHERE nome = 'Morgana';

-- 5) Ragnar e Orion não devem existir (esperado: 0)
SELECT COUNT(*) AS espioes_restantes
FROM jogadores
WHERE nome IN ('Ragnar', 'Orion');

-- Reativa o modo de segurança do Workbench
SET SQL_SAFE_UPDATES = 1;
