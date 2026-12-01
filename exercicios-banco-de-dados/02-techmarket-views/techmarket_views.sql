-- =============================================================
-- TECHMARKET — TRANSFORMANDO DADOS OPERACIONAIS EM
-- INTELIGÊNCIA DE NEGÓCIO COM VIEWS
-- Banco de Dados II | MySQL 8.0
-- =============================================================
-- Pré-requisito: executar antes o script views_class.sql
-- (cria o banco db_techmarket e carrega os dados).
-- =============================================================

USE db_techmarket;


-- =============================================================
-- ETAPA 1 — PREPARAÇÃO DO AMBIENTE / ANÁLISE DA ESTRUTURA
-- =============================================================
-- Relacionamentos identificados:
--   clientes   1:N pedidos      (pedidos.id_cliente)
--   vendedores 1:N pedidos      (pedidos.id_vendedor)
--   pedidos    1:N itens_pedido (itens_pedido.id_pedido)
--   produtos   1:N itens_pedido (itens_pedido.id_produto)
--
-- Pontos de atenção:
--   * Um pedido pode ter vários itens. Ao juntar pedidos com
--     itens, o pedido se repete em cada linha; por isso a
--     contagem de pedidos usa COUNT(DISTINCT id_pedido).
--   * Apenas pedidos com status 'Faturado' contam como
--     faturamento. 'Cancelado' e 'Pendente' ficam de fora.

-- Conferência da quantidade de registros
SELECT 'clientes' AS tabela, COUNT(*) AS registros FROM clientes
UNION ALL SELECT 'vendedores', COUNT(*) FROM vendedores
UNION ALL SELECT 'produtos', COUNT(*) FROM produtos
UNION ALL SELECT 'pedidos', COUNT(*) FROM pedidos
UNION ALL SELECT 'itens_pedido', COUNT(*) FROM itens_pedido;

-- Pedidos por situação
SELECT status_pedido, COUNT(*) AS qtd_pedidos
FROM pedidos
GROUP BY status_pedido;


-- =============================================================
-- ETAPA 2 — CONSTRUÇÃO DAS VIEWS
-- =============================================================

-- -------------------------------------------------------------
-- MISSÃO 1 — vw_vendas_detalhadas
-- Uma linha por item vendido em pedido FATURADO, com os dados
-- do pedido, cliente, vendedor, produto e os valores:
--   valor_bruto    = quantidade * preco_unitario
--   valor_desconto = valor_bruto * desconto_percentual / 100
--   valor_faturado = valor_bruto - valor_desconto
-- -------------------------------------------------------------
CREATE OR REPLACE VIEW vw_vendas_detalhadas AS
SELECT
    p.id_pedido,
    p.data_pedido,
    c.id_cliente,
    c.nome          AS cliente,
    c.cidade,
    c.estado,
    v.id_vendedor,
    v.nome          AS vendedor,
    v.equipe,
    pr.id_produto,
    pr.descricao    AS produto,
    pr.categoria,
    i.id_item,
    i.quantidade,
    i.preco_unitario,
    i.desconto_percentual,
    ROUND(i.quantidade * i.preco_unitario, 2) AS valor_bruto,
    ROUND(i.quantidade * i.preco_unitario * i.desconto_percentual / 100, 2) AS valor_desconto,
    ROUND(i.quantidade * i.preco_unitario * (1 - i.desconto_percentual / 100), 2) AS valor_faturado
FROM pedidos p
INNER JOIN clientes     c  ON c.id_cliente  = p.id_cliente
INNER JOIN vendedores   v  ON v.id_vendedor = p.id_vendedor
INNER JOIN itens_pedido i  ON i.id_pedido   = p.id_pedido
INNER JOIN produtos     pr ON pr.id_produto = i.id_produto
WHERE p.status_pedido = 'Faturado';

-- 1.1) Todas as vendas, do maior para o menor valor faturado
SELECT *
FROM vw_vendas_detalhadas
ORDER BY valor_faturado DESC;

-- 1.2) Os cinco itens de venda com maior valor faturado
SELECT id_pedido, cliente, produto, quantidade, valor_faturado
FROM vw_vendas_detalhadas
ORDER BY valor_faturado DESC
LIMIT 5;

-- 1.3) Vendas para clientes do Paraná, por data da operação
SELECT data_pedido, id_pedido, cliente, cidade, produto,
       quantidade, valor_faturado
FROM vw_vendas_detalhadas
WHERE estado = 'PR'
ORDER BY data_pedido, id_pedido;


-- -------------------------------------------------------------
-- MISSÃO 2 — vw_desempenho_vendedores
-- Uma linha por vendedor. COUNT(DISTINCT id_pedido) evita contar
-- o mesmo pedido várias vezes quando ele tem mais de um produto.
-- A view reaproveita vw_vendas_detalhadas (só vendas faturadas).
-- LEFT JOIN mantém vendedores que ainda não faturaram (com zero).
-- -------------------------------------------------------------
CREATE OR REPLACE VIEW vw_desempenho_vendedores AS
SELECT
    ve.id_vendedor,
    ve.nome   AS vendedor,
    ve.equipe,
    COUNT(DISTINCT vd.id_pedido)        AS qtd_pedidos,
    COALESCE(SUM(vd.quantidade), 0)     AS unidades_vendidas,
    COALESCE(SUM(vd.valor_faturado), 0) AS faturamento
FROM vendedores ve
LEFT JOIN vw_vendas_detalhadas vd ON vd.id_vendedor = ve.id_vendedor
GROUP BY ve.id_vendedor, ve.nome, ve.equipe;

-- 2.1) Ranking de vendedores por faturamento, com ticket médio
--      (faturamento / quantidade de PEDIDOS, não de itens)
SELECT
    vendedor,
    equipe,
    qtd_pedidos,
    unidades_vendidas,
    faturamento,
    COALESCE(ROUND(faturamento / NULLIF(qtd_pedidos, 0), 2), 0) AS ticket_medio
FROM vw_desempenho_vendedores
ORDER BY faturamento DESC;

-- 2.2) Faturamento total e pedidos por equipe comercial
--      (cada pedido pertence a um único vendedor, então somar os
--      pedidos dos vendedores não duplica pedidos da equipe)
SELECT
    equipe,
    SUM(qtd_pedidos) AS qtd_pedidos,
    SUM(faturamento) AS faturamento_total
FROM vw_desempenho_vendedores
GROUP BY equipe
ORDER BY faturamento_total DESC;


-- -------------------------------------------------------------
-- MISSÃO 3 — vw_desempenho_produtos
-- Uma linha por produto: unidades vendidas, número de pedidos
-- faturados em que apareceu e receita líquida (com desconto).
-- LEFT JOIN mantém produtos sem venda faturada (com zero).
-- -------------------------------------------------------------
CREATE OR REPLACE VIEW vw_desempenho_produtos AS
SELECT
    pr.id_produto,
    pr.descricao AS produto,
    pr.categoria,
    COALESCE(SUM(vd.quantidade), 0)     AS unidades_vendidas,
    COUNT(DISTINCT vd.id_pedido)        AS qtd_pedidos,
    COALESCE(SUM(vd.valor_faturado), 0) AS receita
FROM produtos pr
LEFT JOIN vw_vendas_detalhadas vd ON vd.id_produto = pr.id_produto
GROUP BY pr.id_produto, pr.descricao, pr.categoria;

-- 3.1) Produtos com maior receita
SELECT produto, categoria, unidades_vendidas, receita
FROM vw_desempenho_produtos
ORDER BY receita DESC;

-- 3.2) Categorias com faturamento acima de R$ 2.000,00
SELECT
    categoria,
    SUM(unidades_vendidas) AS unidades_vendidas,
    SUM(receita)           AS faturamento
FROM vw_desempenho_produtos
GROUP BY categoria
HAVING SUM(receita) > 2000
ORDER BY faturamento DESC;

-- 3.3) Três produtos com maior valor médio faturado por unidade
--      (receita líquida / unidades vendidas, já com desconto)
SELECT
    produto,
    categoria,
    unidades_vendidas,
    receita,
    ROUND(receita / NULLIF(unidades_vendidas, 0), 2) AS valor_medio_unidade
FROM vw_desempenho_produtos
WHERE unidades_vendidas > 0
ORDER BY valor_medio_unidade DESC
LIMIT 3;


-- -------------------------------------------------------------
-- MISSÃO 4 — vw_resumo_clientes
-- Todos os clientes cadastrados (LEFT JOIN), com quantidade de
-- pedidos faturados e valor total gasto. Quem não comprou
-- aparece com zero (COALESCE).
-- -------------------------------------------------------------
CREATE OR REPLACE VIEW vw_resumo_clientes AS
SELECT
    c.id_cliente,
    c.nome AS cliente,
    c.cidade,
    c.estado,
    COUNT(DISTINCT vd.id_pedido)        AS qtd_pedidos,
    COALESCE(SUM(vd.valor_faturado), 0) AS valor_total
FROM clientes c
LEFT JOIN vw_vendas_detalhadas vd ON vd.id_cliente = c.id_cliente
GROUP BY c.id_cliente, c.nome, c.cidade, c.estado;

-- 4.1) Ranking de clientes por valor acumulado, com ticket médio
SELECT
    cliente,
    cidade,
    estado,
    qtd_pedidos,
    valor_total,
    COALESCE(ROUND(valor_total / NULLIF(qtd_pedidos, 0), 2), 0) AS ticket_medio
FROM vw_resumo_clientes
ORDER BY valor_total DESC;

-- 4.2) Classificação dos clientes: VIP / Regular / Sem compras
SELECT
    cliente,
    estado,
    qtd_pedidos,
    valor_total,
    CASE
        WHEN valor_total >= 5000 THEN 'VIP'
        WHEN valor_total > 0     THEN 'Regular'
        ELSE 'Sem compras'
    END AS classificacao
FROM vw_resumo_clientes
ORDER BY valor_total DESC;

-- 4.3) Por estado: faturamento total, clientes cadastrados e
--      média de faturamento por cliente cadastrado
SELECT
    estado,
    SUM(valor_total)           AS faturamento_total,
    COUNT(*)                   AS clientes_cadastrados,
    ROUND(AVG(valor_total), 2) AS media_por_cliente
FROM vw_resumo_clientes
GROUP BY estado
ORDER BY faturamento_total DESC;


-- =============================================================
-- ETAPA 3 — INTEGRAÇÃO DE VIEWS
-- MISSÃO 5 — O PAINEL EXECUTIVO
-- Todas as consultas abaixo usam somente as VIEWS como fonte.
-- =============================================================

-- 5.1) Desempenho por equipe comercial: pedidos, faturamento e
--      ticket médio. A contagem vem de vw_desempenho_vendedores,
--      que já usa COUNT(DISTINCT id_pedido); como cada pedido tem
--      um único vendedor, a soma por equipe não duplica pedidos.
SELECT
    equipe,
    SUM(qtd_pedidos) AS qtd_pedidos,
    SUM(faturamento) AS faturamento,
    ROUND(SUM(faturamento) / NULLIF(SUM(qtd_pedidos), 0), 2) AS ticket_medio
FROM vw_desempenho_vendedores
GROUP BY equipe
ORDER BY faturamento DESC;

-- 5.1-b) Complemento (integra DUAS views): quais categorias mais
--      contribuem para o resultado de cada equipe.
--      vw_vendas_detalhadas  -> faturamento por equipe e categoria
--      vw_desempenho_vendedores -> faturamento total da equipe
SELECT
    cat.equipe,
    cat.categoria,
    cat.faturamento_categoria,
    eq.faturamento_equipe,
    ROUND(cat.faturamento_categoria * 100 / eq.faturamento_equipe, 2) AS perc_na_equipe
FROM (
    SELECT equipe, categoria, SUM(valor_faturado) AS faturamento_categoria
    FROM vw_vendas_detalhadas
    GROUP BY equipe, categoria
) AS cat
INNER JOIN (
    SELECT equipe, SUM(faturamento) AS faturamento_equipe
    FROM vw_desempenho_vendedores
    GROUP BY equipe
) AS eq ON eq.equipe = cat.equipe
ORDER BY cat.equipe, cat.faturamento_categoria DESC;

-- 5.2) Faturamento por categoria e % de participação no total
--      da empresa (duas casas decimais). O total da empresa vem
--      de vw_desempenho_vendedores, e o da categoria de
--      vw_desempenho_produtos (integração de duas views).
SELECT
    categoria,
    SUM(receita) AS faturamento,
    ROUND(
        SUM(receita) * 100 /
        (SELECT SUM(faturamento) FROM vw_desempenho_vendedores),
    2) AS percentual_participacao
FROM vw_desempenho_produtos
GROUP BY categoria
ORDER BY faturamento DESC;

-- 5.3) Clientes acima da média de faturamento dos clientes que
--      têm compras efetivadas, com a diferença em reais.
SELECT
    cliente,
    estado,
    valor_total,
    ROUND(valor_total - (
        SELECT AVG(valor_total) FROM vw_resumo_clientes WHERE qtd_pedidos > 0
    ), 2) AS diferenca_para_media
FROM vw_resumo_clientes
WHERE valor_total > (
    SELECT AVG(valor_total) FROM vw_resumo_clientes WHERE qtd_pedidos > 0
)
ORDER BY valor_total DESC;

-- Média usada como referência
SELECT ROUND(AVG(valor_total), 2) AS media_clientes_com_compra
FROM vw_resumo_clientes
WHERE qtd_pedidos > 0;


-- =============================================================
-- ETAPA 4 — MANUTENÇÃO E ANÁLISE TÉCNICA
-- MISSÃO 6 — Desconto total por vendedor
-- CREATE OR REPLACE VIEW atualiza a definição mantendo o mesmo
-- nome. Os campos anteriores continuam iguais e o novo campo
-- desconto_total entra no final.
-- =============================================================
CREATE OR REPLACE VIEW vw_desempenho_vendedores AS
SELECT
    ve.id_vendedor,
    ve.nome   AS vendedor,
    ve.equipe,
    COUNT(DISTINCT vd.id_pedido)        AS qtd_pedidos,
    COALESCE(SUM(vd.quantidade), 0)     AS unidades_vendidas,
    COALESCE(SUM(vd.valor_faturado), 0) AS faturamento,
    COALESCE(SUM(vd.valor_desconto), 0) AS desconto_total
FROM vendedores ve
LEFT JOIN vw_vendas_detalhadas vd ON vd.id_vendedor = ve.id_vendedor
GROUP BY ve.id_vendedor, ve.nome, ve.equipe;

-- Novo indicador
SELECT vendedor, equipe, faturamento, desconto_total
FROM vw_desempenho_vendedores
ORDER BY desconto_total DESC;

-- Reexecução dos relatórios anteriores que dependem da view
-- (continuam funcionando sem nenhuma alteração)
SELECT vendedor, equipe, qtd_pedidos, unidades_vendidas, faturamento,
       COALESCE(ROUND(faturamento / NULLIF(qtd_pedidos, 0), 2), 0) AS ticket_medio
FROM vw_desempenho_vendedores
ORDER BY faturamento DESC;

SELECT equipe, SUM(qtd_pedidos) AS qtd_pedidos, SUM(faturamento) AS faturamento_total
FROM vw_desempenho_vendedores
GROUP BY equipe
ORDER BY faturamento_total DESC;

SELECT equipe, SUM(qtd_pedidos) AS qtd_pedidos, SUM(faturamento) AS faturamento,
       ROUND(SUM(faturamento) / NULLIF(SUM(qtd_pedidos), 0), 2) AS ticket_medio
FROM vw_desempenho_vendedores
GROUP BY equipe
ORDER BY faturamento DESC;

SELECT categoria, SUM(receita) AS faturamento,
       ROUND(SUM(receita) * 100 / (SELECT SUM(faturamento) FROM vw_desempenho_vendedores), 2) AS percentual_participacao
FROM vw_desempenho_produtos
GROUP BY categoria
ORDER BY faturamento DESC;

-- Conferência de consistência: o total faturado deve ser o mesmo
-- em todas as views (nenhuma duplicação de pedidos ou valores)
SELECT
    (SELECT SUM(valor_faturado) FROM vw_vendas_detalhadas)     AS total_vendas_detalhadas,
    (SELECT SUM(faturamento)    FROM vw_desempenho_vendedores) AS total_vendedores,
    (SELECT SUM(receita)        FROM vw_desempenho_produtos)   AS total_produtos,
    (SELECT SUM(valor_total)    FROM vw_resumo_clientes)       AS total_clientes;


/* =============================================================
   QUESTÕES DE ANÁLISE
   =============================================================

1) Qual é a vantagem de modificar uma VIEW em vez de alterar
   individualmente todos os relatórios que dependem dela?
   A regra de negócio fica em um único lugar. Ao alterar a view,
   todos os relatórios que a consultam passam a usar a nova
   definição automaticamente, sem precisar reescrever cada
   consulta. Isso reduz retrabalho e evita que relatórios
   diferentes calculem o mesmo indicador de formas diferentes.
   Na Missão 6, por exemplo, o desconto foi incluído na view e
   todos os relatórios anteriores continuaram funcionando.

2) Qual é a diferença entre consultar uma tabela original e
   consultar uma VIEW?
   A tabela armazena os dados fisicamente. A view é uma consulta
   salva com um nome: ao ser consultada, o MySQL executa a
   consulta definida nela sobre as tabelas originais. Para quem
   usa, a view parece uma tabela, mas esconde os JOINs, filtros
   (como status 'Faturado') e cálculos (valor faturado, desconto).

3) Uma VIEW tradicional armazena fisicamente os resultados de
   sua consulta? O que acontece quando os dados das tabelas de
   origem são modificados?
   Não. Ela armazena apenas a definição da consulta (o MySQL não
   tem views materializadas nativas). Como a consulta é executada
   a cada acesso, qualquer INSERT, UPDATE ou DELETE nas tabelas
   de origem aparece imediatamente no resultado da view.

4) O que pode acontecer com os relatórios se uma VIEW utilizada
   por eles for excluída?
   Os relatórios param de funcionar e retornam erro de objeto
   inexistente. Views que dependem dela também ficam inválidas:
   aqui, vw_desempenho_vendedores, vw_desempenho_produtos e
   vw_resumo_clientes dependem de vw_vendas_detalhadas, então
   excluir essa view quebraria praticamente todo o painel.

5) Em quais situações o uso excessivo de VIEWS pode dificultar a
   manutenção ou prejudicar o desempenho?
   Quando há muitas views encadeadas (view sobre view sobre view),
   fica difícil saber de onde vem cada número e qual o impacto de
   uma alteração. No desempenho, cada consulta reexecuta toda a
   cadeia de JOINs e agregações; com grande volume de dados, views
   com GROUP BY, DISTINCT ou subconsultas não podem ser
   "mescladas" pelo otimizador e viram tabelas temporárias, o que
   deixa as consultas lentas. Também há risco de views duplicadas
   ou abandonadas que ninguém sabe se ainda são usadas.


   =============================================================
   PARECER GERENCIAL
   =============================================================
   Dos 12 pedidos registrados, 10 foram faturados e somam
   R$ 27.452,00 líquidos (1 cancelado e 1 pendente ficaram fora).
   A equipe Sudeste lidera com R$ 16.541,00 em apenas 4 pedidos
   (ticket médio de R$ 4.135,25), contra R$ 10.911,00 em 6 pedidos
   da equipe Sul (ticket de R$ 1.818,50). Todo o resultado do
   Sudeste vem de Ricardo Oliveira, o vendedor de maior
   faturamento, enquanto Juliana Ferreira ainda não faturou nada.
   A categoria Computadores (Notebook Pro) responde por 59,83% da
   receita, o que mostra forte dependência de um único produto;
   periféricos e acessórios vendem mais unidades, mas pesam pouco
   no faturamento. Felipe Costa (SP) e Ana Souza (PR) são os
   clientes VIP, e três clientes (Daniel Rocha, Gabriela Martins e
   Henrique Dias) ainda não têm compras faturadas, sendo o público
   ideal para a campanha de fidelização. Recomenda-se oferecer
   acessórios junto aos notebooks, acompanhar os descontos (Ricardo
   concedeu R$ 1.459,00) e apoiar Juliana Ferreira com metas.
============================================================= */
