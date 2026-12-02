-- =====================================================================
-- Banco de Dados II | Data Analytics Challenge - RETAIL ANALYTICS
-- Consultas SQL dos 5 KPIs (MySQL 8.0+)
-- Período da base: 01/01/2026 a 31/10/2026 | 360 vendas
--
-- Convenções usadas em todas as consultas:
--   * Receita líquida de uma venda = quantidade * preco_unitario * (1 - desconto_percentual / 100)
--   * Custo de uma venda          = quantidade * custo_unitario (tabela produtos)
--   * Receita e margem consideram apenas vendas com status = 'Concluída'
--     (canceladas e devolvidas não geram receita para a empresa)
-- =====================================================================

USE retail_analytics;


-- ---------------------------------------------------------------------
-- KPI 1 - FATURAMENTO LÍQUIDO MENSAL
-- Objetivo: acompanhar a evolução da receita ao longo dos meses e
--           identificar meses de alta e de queda.
-- ---------------------------------------------------------------------
SELECT
    DATE_FORMAT(v.data_venda, '%Y-%m')                                        AS mes,
    COUNT(*)                                                                  AS qtd_vendas,
    SUM(v.quantidade)                                                         AS itens_vendidos,
    ROUND(SUM(v.quantidade * v.preco_unitario * (1 - v.desconto_percentual / 100)), 2) AS receita_liquida
FROM vendas v
WHERE v.status = 'Concluída'
GROUP BY DATE_FORMAT(v.data_venda, '%Y-%m')
ORDER BY mes;

-- Total do período (cartão do dashboard)
SELECT
    COUNT(*)                                                                  AS qtd_vendas,
    ROUND(SUM(v.quantidade * v.preco_unitario * (1 - v.desconto_percentual / 100)), 2) AS receita_liquida_total
FROM vendas v
WHERE v.status = 'Concluída';


-- ---------------------------------------------------------------------
-- KPI 2 - TICKET MÉDIO POR LOJA
-- Objetivo: medir quanto, em média, cada venda gera em cada loja,
--           para comparar o desempenho comercial entre as unidades.
-- ---------------------------------------------------------------------
SELECT
    l.nome                                                                    AS loja,
    l.cidade,
    COUNT(*)                                                                  AS qtd_vendas,
    ROUND(SUM(v.quantidade * v.preco_unitario * (1 - v.desconto_percentual / 100)), 2) AS receita_liquida,
    ROUND(SUM(v.quantidade * v.preco_unitario * (1 - v.desconto_percentual / 100)) / COUNT(*), 2) AS ticket_medio
FROM vendas v
INNER JOIN lojas l ON l.id = v.loja_id
WHERE v.status = 'Concluída'
GROUP BY l.id, l.nome, l.cidade
ORDER BY ticket_medio DESC;


-- ---------------------------------------------------------------------
-- KPI 3 - MARGEM BRUTA ESTIMADA POR CATEGORIA
-- Objetivo: saber quais categorias trazem mais lucro (não só receita)
--           e qual a participação de cada uma no faturamento.
-- ---------------------------------------------------------------------
SELECT
    p.categoria,
    SUM(v.quantidade)                                                         AS itens_vendidos,
    ROUND(SUM(v.quantidade * v.preco_unitario * (1 - v.desconto_percentual / 100)), 2) AS receita_liquida,
    ROUND(SUM(v.quantidade * p.custo_unitario), 2)                            AS custo_total,
    ROUND(SUM(v.quantidade * v.preco_unitario * (1 - v.desconto_percentual / 100))
        - SUM(v.quantidade * p.custo_unitario), 2)                            AS margem_bruta,
    ROUND(100 * (SUM(v.quantidade * v.preco_unitario * (1 - v.desconto_percentual / 100))
        - SUM(v.quantidade * p.custo_unitario))
        / SUM(v.quantidade * v.preco_unitario * (1 - v.desconto_percentual / 100)), 1) AS margem_percentual
FROM vendas v
INNER JOIN produtos p ON p.id = v.produto_id
WHERE v.status = 'Concluída'
GROUP BY p.categoria
ORDER BY margem_bruta DESC;


-- ---------------------------------------------------------------------
-- KPI 4 - TAXA DE PERDA (CANCELAMENTOS + DEVOLUÇÕES) POR LOJA
-- Objetivo: identificar lojas com problemas operacionais ou de
--           atendimento que fazem a empresa perder vendas já fechadas.
-- ---------------------------------------------------------------------
SELECT
    l.nome                                                                    AS loja,
    COUNT(*)                                                                  AS total_vendas,
    SUM(CASE WHEN v.status = 'Cancelada' THEN 1 ELSE 0 END)                   AS canceladas,
    SUM(CASE WHEN v.status = 'Devolvida' THEN 1 ELSE 0 END)                   AS devolvidas,
    ROUND(100 * SUM(CASE WHEN v.status IN ('Cancelada', 'Devolvida') THEN 1 ELSE 0 END)
        / COUNT(*), 1)                                                        AS taxa_perda_percentual,
    ROUND(SUM(CASE WHEN v.status IN ('Cancelada', 'Devolvida')
        THEN v.quantidade * v.preco_unitario * (1 - v.desconto_percentual / 100)
        ELSE 0 END), 2)                                                       AS receita_perdida
FROM vendas v
INNER JOIN lojas l ON l.id = v.loja_id
GROUP BY l.id, l.nome
ORDER BY taxa_perda_percentual DESC;


-- ---------------------------------------------------------------------
-- KPI 5 - IMPACTO DO DESCONTO NA MARGEM E NO VOLUME
-- Objetivo: verificar se conceder desconto realmente aumenta a
--           quantidade vendida ou se apenas reduz a margem.
-- ---------------------------------------------------------------------
SELECT
    CONCAT(CAST(v.desconto_percentual AS UNSIGNED), '%')                      AS faixa_desconto,
    COUNT(*)                                                                  AS qtd_vendas,
    ROUND(AVG(v.quantidade), 2)                                               AS itens_por_venda,
    ROUND(SUM(v.quantidade * v.preco_unitario * v.desconto_percentual / 100), 2) AS valor_concedido_desconto,
    ROUND(SUM(v.quantidade * v.preco_unitario * (1 - v.desconto_percentual / 100)), 2) AS receita_liquida,
    ROUND(100 * (SUM(v.quantidade * v.preco_unitario * (1 - v.desconto_percentual / 100))
        - SUM(v.quantidade * p.custo_unitario))
        / SUM(v.quantidade * v.preco_unitario * (1 - v.desconto_percentual / 100)), 1) AS margem_percentual
FROM vendas v
INNER JOIN produtos p ON p.id = v.produto_id
WHERE v.status = 'Concluída'
GROUP BY v.desconto_percentual
ORDER BY v.desconto_percentual;


-- ---------------------------------------------------------------------
-- KPI 6 - USO DE DESCONTO x FATURAMENTO POR MÊS
-- Objetivo: verificar se os meses em que a rede deu mais desconto
--           foram também os meses de maior faturamento.
-- ---------------------------------------------------------------------
SELECT
    DATE_FORMAT(v.data_venda, '%Y-%m')                                        AS mes,
    COUNT(*)                                                                  AS qtd_vendas,
    SUM(CASE WHEN v.desconto_percentual > 0 THEN 1 ELSE 0 END)                AS vendas_com_desconto,
    ROUND(100 * SUM(CASE WHEN v.desconto_percentual > 0 THEN 1 ELSE 0 END)
        / COUNT(*), 1)                                                        AS pct_vendas_com_desconto,
    ROUND(AVG(v.desconto_percentual), 1)                                      AS desconto_medio_percentual,
    ROUND(SUM(v.quantidade * v.preco_unitario * (1 - v.desconto_percentual / 100)), 2) AS receita_liquida
FROM vendas v
WHERE v.status = 'Concluída'
GROUP BY DATE_FORMAT(v.data_venda, '%Y-%m')
ORDER BY mes;
