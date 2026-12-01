-- =============================================================
-- HANDS-ON — ENGENHARIA DE DADOS:
-- STORED PROCEDURES E ARQUITETURA MEDALHÃO
-- AgroTech Digital | Banco de Dados II | MySQL 8.0
-- Arquivo: hands_on_medalhao.sql
-- =============================================================
-- Pré-requisito: executar os scripts do professor, nesta ordem:
--   01_camada_bronze.sql
--   02_camada_silver.sql
--   03_camada_gold.sql
--   04_procedure_silver_desafio.sql (procedure inicial com erros,
--                                    substituída por este arquivo)
--
-- Fluxo:  db_bronze (bruto) -> db_silver (tratado) -> db_gold (KPIs)
-- A Bronze NÃO é alterada: todo tratamento ocorre na carga Silver.
-- =============================================================

CREATE DATABASE IF NOT EXISTS db_sp CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;


-- =============================================================
-- DIAGNÓSTICO DA BRONZE (somente leitura, sem UPDATE/DELETE)
-- =============================================================
SELECT COUNT(*) AS clientes_bronze FROM db_bronze.tb_clientes_raw;
SELECT COUNT(*) AS vendas_bronze   FROM db_bronze.tb_vendas_raw;

-- Formatos de data encontrados nas vendas
SELECT
    CASE
        WHEN data_venda REGEXP '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'   THEN 'YYYY-MM-DD'
        WHEN data_venda REGEXP '^[0-9]{4}/[0-9]{2}/[0-9]{2}$'   THEN 'YYYY/MM/DD'
        WHEN data_venda REGEXP '^[0-9]{2}-[0-9]{2}-[0-9]{4}$'   THEN 'DD-MM-YYYY'
        WHEN data_venda REGEXP '^[0-9]{4}[.][0-9]{2}[.][0-9]{2}$' THEN 'YYYY.MM.DD'
        ELSE 'NAO RECONHECIDO'
    END AS formato,
    COUNT(*) AS qtd
FROM db_bronze.tb_vendas_raw
GROUP BY formato;

-- E-mails incompletos
SELECT id_cliente, nome, email
FROM db_bronze.tb_clientes_raw
WHERE email NOT LIKE '%@%.%';

-- Valores não numéricos, zero ou negativos
SELECT * FROM db_bronze.tb_vendas_raw
WHERE valor_venda IN ('NaN', '0') OR valor_venda LIKE '-%';

-- Vendas de cliente inexistente
SELECT v.*
FROM db_bronze.tb_vendas_raw v
LEFT JOIN db_bronze.tb_clientes_raw c ON c.id_cliente = v.id_cliente
WHERE c.id_cliente IS NULL;


-- =============================================================
-- PARTE 1 — PROCEDURE SILVER  (Bronze -> Silver)
-- db_sp.sp_carregar_silver()
-- =============================================================
-- Regras implementadas:
--  * Datas: YYYY-MM-DD, YYYY/MM/DD, DD-MM-YYYY e YYYY.MM.DD são
--    identificadas por REGEXP e convertidas com STR_TO_DATE.
--    Formatos não reconhecidos viram NULL (venda rejeitada).
--  * Valores: com vírgula -> ponto é milhar e vírgula é decimal
--    ("1.200,00" -> 1200.00); sem vírgula -> ponto é decimal
--    ("150.5" -> 150.50). Texto não numérico ("NaN") vira NULL.
--  * E-mail: formato válido -> VALIDO; termina exatamente em
--    "@gmail" -> acrescenta ".com" e marca CORRIGIDO; demais
--    incompletos -> email NULL e status INVALIDO.
--  * Vendas rejeitadas recebem UM motivo, nesta prioridade:
--    CLIENTE_INEXISTENTE > VALOR_INVALIDO > VALOR_NAO_POSITIVO
--    > DATA_INVALIDA.
--  * Transação: limpa a Silver e recarrega tudo; em caso de erro
--    faz ROLLBACK, mantendo a Silver anterior intacta.
--    Reexecutar o CALL produz sempre o mesmo resultado.
-- =============================================================
DROP PROCEDURE IF EXISTS db_sp.sp_carregar_silver;

DELIMITER $$

CREATE PROCEDURE db_sp.sp_carregar_silver()
BEGIN
    -- Em qualquer erro: desfaz a transação, remove a tabela de
    -- trabalho e devolve o erro original para quem chamou.
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        DROP TEMPORARY TABLE IF EXISTS tmp_vendas_tratadas;
        RESIGNAL;
    END;

    -- Tabela de trabalho com os valores e datas já convertidos
    DROP TEMPORARY TABLE IF EXISTS tmp_vendas_tratadas;

    CREATE TEMPORARY TABLE tmp_vendas_tratadas AS
    SELECT
        b.id_venda,
        b.id_cliente,
        b.valor_venda AS valor_original,
        b.data_venda  AS data_original,
        b.produto,

        -- Valor monetário normalizado (NULL = não numérico)
        CAST(
            CASE
                -- Formato brasileiro: vírgula decimal, ponto de milhar
                WHEN TRIM(b.valor_venda) REGEXP '^-?[0-9]{1,3}([.][0-9]{3})*,[0-9]{1,2}$'
                  OR TRIM(b.valor_venda) REGEXP '^-?[0-9]+,[0-9]{1,2}$'
                    THEN REPLACE(REPLACE(TRIM(b.valor_venda), '.', ''), ',', '.')
                -- Formato internacional / inteiro: ponto decimal
                WHEN TRIM(b.valor_venda) REGEXP '^-?[0-9]+([.][0-9]+)?$'
                    THEN TRIM(b.valor_venda)
                ELSE NULL
            END
        AS DECIMAL(12,2)) AS valor_tratado,

        -- Data convertida para DATE (NULL = formato não reconhecido)
        CASE
            WHEN TRIM(b.data_venda) REGEXP '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
                THEN STR_TO_DATE(TRIM(b.data_venda), '%Y-%m-%d')
            WHEN TRIM(b.data_venda) REGEXP '^[0-9]{4}/[0-9]{2}/[0-9]{2}$'
                THEN STR_TO_DATE(TRIM(b.data_venda), '%Y/%m/%d')
            WHEN TRIM(b.data_venda) REGEXP '^[0-9]{2}-[0-9]{2}-[0-9]{4}$'
                THEN STR_TO_DATE(TRIM(b.data_venda), '%d-%m-%Y')
            WHEN TRIM(b.data_venda) REGEXP '^[0-9]{4}[.][0-9]{2}[.][0-9]{2}$'
                THEN STR_TO_DATE(TRIM(b.data_venda), '%Y.%m.%d')
            ELSE NULL
        END AS data_tratada
    FROM db_bronze.tb_vendas_raw b;

    START TRANSACTION;

    -- Limpeza controlada (DELETE, e não TRUNCATE, porque TRUNCATE
    -- faz commit implícito e não poderia ser desfeito).
    -- Ordem: filhas antes da tabela de clientes (chave estrangeira).
    DELETE FROM db_silver.tb_vendas_rejeitadas;
    DELETE FROM db_silver.tb_vendas;
    DELETE FROM db_silver.tb_clientes;

    -- 1) Clientes tratados (todos os clientes são preservados)
    INSERT INTO db_silver.tb_clientes
        (id_cliente, nome, email, status_email, cidade, data_cadastro)
    SELECT
        c.id_cliente,
        TRIM(c.nome),
        CASE
            WHEN LOWER(TRIM(c.email)) REGEXP '^[a-z0-9._%+-]+@[a-z0-9-]+([.][a-z0-9-]+)*[.][a-z]{2,}$'
                THEN LOWER(TRIM(c.email))
            WHEN LOWER(TRIM(c.email)) REGEXP '^[a-z0-9._%+-]+@gmail$'
                THEN CONCAT(LOWER(TRIM(c.email)), '.com')
            ELSE NULL
        END AS email,
        CASE
            WHEN LOWER(TRIM(c.email)) REGEXP '^[a-z0-9._%+-]+@[a-z0-9-]+([.][a-z0-9-]+)*[.][a-z]{2,}$'
                THEN 'VALIDO'
            WHEN LOWER(TRIM(c.email)) REGEXP '^[a-z0-9._%+-]+@gmail$'
                THEN 'CORRIGIDO'
            ELSE 'INVALIDO'
        END AS status_email,
        TRIM(c.cidade),
        CASE
            WHEN TRIM(c.data_cadastro) REGEXP '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
                THEN STR_TO_DATE(TRIM(c.data_cadastro), '%Y-%m-%d')
            WHEN TRIM(c.data_cadastro) REGEXP '^[0-9]{4}/[0-9]{2}/[0-9]{2}$'
                THEN STR_TO_DATE(TRIM(c.data_cadastro), '%Y/%m/%d')
            WHEN TRIM(c.data_cadastro) REGEXP '^[0-9]{2}-[0-9]{2}-[0-9]{4}$'
                THEN STR_TO_DATE(TRIM(c.data_cadastro), '%d-%m-%Y')
            WHEN TRIM(c.data_cadastro) REGEXP '^[0-9]{4}[.][0-9]{2}[.][0-9]{2}$'
                THEN STR_TO_DATE(TRIM(c.data_cadastro), '%Y.%m.%d')
            ELSE NULL
        END AS data_cadastro
    FROM db_bronze.tb_clientes_raw c;

    -- 2) Vendas válidas: cliente existente, valor numérico > 0,
    --    data válida e id_venda original preservado
    INSERT INTO db_silver.tb_vendas
        (id_venda, id_cliente, valor_venda, data_venda, produto)
    SELECT
        t.id_venda,
        t.id_cliente,
        t.valor_tratado,
        t.data_tratada,
        t.produto
    FROM tmp_vendas_tratadas t
    INNER JOIN db_silver.tb_clientes c ON c.id_cliente = t.id_cliente
    WHERE t.valor_tratado IS NOT NULL
      AND t.valor_tratado > 0
      AND t.data_tratada IS NOT NULL;

    -- 3) Vendas rejeitadas, com o motivo principal pela prioridade
    INSERT INTO db_silver.tb_vendas_rejeitadas
        (id_venda, id_cliente, valor_venda_original, data_venda_original, produto, motivo)
    SELECT
        t.id_venda,
        t.id_cliente,
        t.valor_original,
        t.data_original,
        t.produto,
        CASE
            WHEN c.id_cliente IS NULL     THEN 'CLIENTE_INEXISTENTE'
            WHEN t.valor_tratado IS NULL  THEN 'VALOR_INVALIDO'
            WHEN t.valor_tratado <= 0     THEN 'VALOR_NAO_POSITIVO'
            WHEN t.data_tratada IS NULL   THEN 'DATA_INVALIDA'
        END AS motivo
    FROM tmp_vendas_tratadas t
    LEFT JOIN db_silver.tb_clientes c ON c.id_cliente = t.id_cliente
    WHERE c.id_cliente IS NULL
       OR t.valor_tratado IS NULL
       OR t.valor_tratado <= 0
       OR t.data_tratada IS NULL;

    COMMIT;

    DROP TEMPORARY TABLE IF EXISTS tmp_vendas_tratadas;
END $$

DELIMITER ;


-- =============================================================
-- PARTE 2 — PROCEDURE GOLD  (Silver -> Gold)
-- db_sp.sp_carregar_gold()
-- =============================================================
-- * Uma linha por cliente (LEFT JOIN: clientes sem vendas também
--   aparecem, com zero nos três indicadores via COALESCE).
-- * Indicadores com SUM, COUNT e AVG a partir da Silver.
-- * Resultado intermediário na tabela temporária tmp_resumo_vendas,
--   depois transferido para db_gold.tb_relatorio_vendas.
-- * Transação: a Gold é limpa e recarregada de uma vez; se algo
--   falhar, o ROLLBACK mantém a versão anterior (nunca fica
--   parcialmente carregada). Reexecutar não duplica linhas.
-- =============================================================
DROP PROCEDURE IF EXISTS db_sp.sp_carregar_gold;

DELIMITER $$

CREATE PROCEDURE db_sp.sp_carregar_gold()
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        DROP TEMPORARY TABLE IF EXISTS tmp_resumo_vendas;
        RESIGNAL;
    END;

    -- Tabela temporária com a consolidação por cliente
    DROP TEMPORARY TABLE IF EXISTS tmp_resumo_vendas;

    CREATE TEMPORARY TABLE tmp_resumo_vendas (
        id_cliente   INT PRIMARY KEY,
        nome_cliente VARCHAR(100) NOT NULL,
        total_vendas DECIMAL(14,2) NOT NULL,
        qtd_vendas   INT NOT NULL,
        ticket_medio DECIMAL(14,2) NOT NULL
    );

    INSERT INTO tmp_resumo_vendas
        (id_cliente, nome_cliente, total_vendas, qtd_vendas, ticket_medio)
    SELECT
        c.id_cliente,
        c.nome,
        COALESCE(SUM(v.valor_venda), 0)           AS total_vendas,
        COUNT(v.id_venda)                         AS qtd_vendas,
        COALESCE(ROUND(AVG(v.valor_venda), 2), 0) AS ticket_medio
    FROM db_silver.tb_clientes c
    LEFT JOIN db_silver.tb_vendas v ON v.id_cliente = c.id_cliente
    GROUP BY c.id_cliente, c.nome;

    START TRANSACTION;

    -- Substitui o conteúdo da Gold pelo recálculo atual
    DELETE FROM db_gold.tb_relatorio_vendas;

    INSERT INTO db_gold.tb_relatorio_vendas
        (id_cliente, nome_cliente, total_vendas, qtd_vendas, ticket_medio)
    SELECT id_cliente, nome_cliente, total_vendas, qtd_vendas, ticket_medio
    FROM tmp_resumo_vendas;

    COMMIT;

    -- Remove a tabela temporária ao final
    DROP TEMPORARY TABLE IF EXISTS tmp_resumo_vendas;
END $$

DELIMITER ;


-- =============================================================
-- PARTE 3 — CONSULTAS DE VALIDAÇÃO
-- =============================================================

-- -------------------------------------------------------------
-- TESTE 1 — Processamento da Silver
-- -------------------------------------------------------------
CALL db_sp.sp_carregar_silver();

SELECT * FROM db_silver.tb_clientes ORDER BY id_cliente;

SELECT status_email, COUNT(*) AS clientes
FROM db_silver.tb_clientes
GROUP BY status_email;

SELECT * FROM db_silver.tb_vendas ORDER BY id_venda;

SELECT * FROM db_silver.tb_vendas_rejeitadas ORDER BY id_venda;

SELECT motivo, COUNT(*) AS vendas
FROM db_silver.tb_vendas_rejeitadas
GROUP BY motivo
ORDER BY motivo;

-- Resumo esperado: 25 clientes | 67 vendas válidas | 5 rejeitadas (72 na Bronze)
SELECT
    (SELECT COUNT(*) FROM db_silver.tb_clientes)          AS clientes,
    (SELECT COUNT(*) FROM db_silver.tb_vendas)            AS vendas_validas,
    (SELECT COUNT(*) FROM db_silver.tb_vendas_rejeitadas) AS vendas_rejeitadas,
    (SELECT COUNT(*) FROM db_bronze.tb_vendas_raw)        AS vendas_bronze;

-- -------------------------------------------------------------
-- TESTE 2 — Processamento da Gold
-- -------------------------------------------------------------
CALL db_sp.sp_carregar_gold();

SELECT *
FROM db_gold.tb_relatorio_vendas
ORDER BY total_vendas DESC;

-- -------------------------------------------------------------
-- TESTE 3 — Reexecução (as contagens devem ser as mesmas)
-- -------------------------------------------------------------
CALL db_sp.sp_carregar_silver();
CALL db_sp.sp_carregar_gold();

SELECT
    (SELECT COUNT(*) FROM db_silver.tb_clientes)          AS clientes,
    (SELECT COUNT(*) FROM db_silver.tb_vendas)            AS vendas_validas,
    (SELECT COUNT(*) FROM db_silver.tb_vendas_rejeitadas) AS vendas_rejeitadas,
    (SELECT COUNT(*) FROM db_gold.tb_relatorio_vendas)    AS linhas_gold;

-- Verificação de duplicidade na Gold (esperado: nenhuma linha)
SELECT id_cliente, COUNT(*) AS repeticoes
FROM db_gold.tb_relatorio_vendas
GROUP BY id_cliente
HAVING COUNT(*) > 1;

-- -------------------------------------------------------------
-- TESTE 4 — Conferência dos indicadores
-- -------------------------------------------------------------

-- a) Os três clientes com maior faturamento
SELECT id_cliente, nome_cliente, total_vendas, qtd_vendas, ticket_medio
FROM db_gold.tb_relatorio_vendas
ORDER BY total_vendas DESC
LIMIT 3;

-- b) Cliente com maior ticket médio
SELECT id_cliente, nome_cliente, ticket_medio, qtd_vendas
FROM db_gold.tb_relatorio_vendas
ORDER BY ticket_medio DESC
LIMIT 1;

-- c) Clientes que não realizaram compras válidas
SELECT id_cliente, nome_cliente
FROM db_gold.tb_relatorio_vendas
WHERE qtd_vendas = 0;

-- d) Faturamento total registrado na Silver
SELECT SUM(valor_venda) AS faturamento_silver
FROM db_silver.tb_vendas;

-- e) Faturamento total consolidado na Gold
SELECT SUM(total_vendas) AS faturamento_gold
FROM db_gold.tb_relatorio_vendas;

-- Reconciliação: os dois totais devem ser iguais
SELECT
    (SELECT SUM(valor_venda)  FROM db_silver.tb_vendas)           AS receita_silver,
    (SELECT SUM(total_vendas) FROM db_gold.tb_relatorio_vendas)   AS receita_gold,
    CASE
        WHEN (SELECT SUM(valor_venda) FROM db_silver.tb_vendas)
           = (SELECT SUM(total_vendas) FROM db_gold.tb_relatorio_vendas)
        THEN 'OK - Silver e Gold conferem'
        ELSE 'DIVERGENCIA'
    END AS reconciliacao;


/* =============================================================
   REFLEXÃO TÉCNICA
   =============================================================
1) Por que não corrigimos diretamente os dados da Bronze?
   A Bronze é a cópia fiel do que veio da origem. Mantê-la
   intacta permite auditar, refazer o tratamento se uma regra
   mudar e comparar o dado tratado com o original.

2) Por que um e-mail incompleto não pode ser sempre corrigido
   automaticamente?
   Só é seguro corrigir quando a intenção é óbvia, como
   "fernanda@gmail" -> "fernanda@gmail.com". Em "joao.souza@" não
   existe domínio; completar seria inventar um dado, por isso o
   e-mail fica NULL com status INVALIDO.

3) Qual seria o impacto de contar uma venda de valor NaN no
   cálculo do ticket médio?
   A venda entraria na contagem sem um valor real, aumentando o
   COUNT e distorcendo a média (ou gerando erro na conversão).
   Por isso ela é rejeitada com o motivo VALOR_INVALIDO.

4) O que pode acontecer se a procedure apagar a Silver e falhar
   antes de recarregá-la? Como a transação evita esse problema?
   A Silver ficaria vazia ou pela metade, e a Gold seria
   recalculada com dados errados. Com START TRANSACTION, os
   DELETE e INSERT só são confirmados no COMMIT; se ocorrer erro,
   o handler executa ROLLBACK e os dados anteriores voltam.
============================================================= */
