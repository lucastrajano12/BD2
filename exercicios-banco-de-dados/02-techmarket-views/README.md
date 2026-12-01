# TechMarket — Inteligência de Negócio com VIEWS

Camada de consultas reutilizáveis para a diretoria da TechMarket.

| Arquivo | Descrição |
|---|---|
| `techmarket_views.sql` | Entrega: views, relatórios das Missões 1 a 6, respostas das questões técnicas e parecer gerencial |
| `views_class.sql` | Script do professor (criação e carga do banco `db_techmarket`) |

**Como executar:** primeiro `views_class.sql`, depois `techmarket_views.sql`.

**Views criadas:** `vw_vendas_detalhadas`, `vw_desempenho_vendedores` (com `desconto_total` na Missão 6), `vw_desempenho_produtos` e `vw_resumo_clientes`.

Só pedidos com status **Faturado** entram no faturamento. Os pedidos são contados com `COUNT(DISTINCT)` para não duplicar. O total faturado (R$ 27.452,00) é o mesmo nas quatro views.
