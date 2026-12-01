-- Script 05: CHECKPOINTS. Primeiro executar Bronze; depois Silver; depois Gold.
-- Bronze
SELECT COUNT(*) AS clientes_bronze FROM db_bronze.tb_clientes_raw;
SELECT COUNT(*) AS vendas_bronze FROM db_bronze.tb_vendas_raw;
SELECT * FROM db_bronze.tb_clientes_raw WHERE email NOT LIKE '%@%.%';
SELECT * FROM db_bronze.tb_vendas_raw WHERE valor_venda IN ('NaN','0','-20,00');

-- Silver (executar após corrigir e chamar a procedure)
SELECT status_email, COUNT(*) AS clientes FROM db_silver.tb_clientes GROUP BY status_email;
SELECT motivo, COUNT(*) AS vendas FROM db_silver.tb_vendas_rejeitadas GROUP BY motivo ORDER BY motivo;
SELECT COUNT(*) AS vendas_validas, SUM(valor_venda) AS receita_silver FROM db_silver.tb_vendas;

-- Gold (executar após construir o INSERT ou procedure Gold)
SELECT * FROM db_gold.tb_relatorio_vendas ORDER BY total_vendas DESC LIMIT 5;
SELECT SUM(total_vendas) AS receita_gold FROM db_gold.tb_relatorio_vendas;
SELECT
 (SELECT SUM(valor_venda) FROM db_silver.tb_vendas) AS receita_silver,
 (SELECT SUM(total_vendas) FROM db_gold.tb_relatorio_vendas) AS receita_gold;
