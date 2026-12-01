# AgroTech Digital — Stored Procedures e Arquitetura Medalhão

Pipeline Bronze → Silver → Gold em MySQL.

| Arquivo | Descrição |
|---|---|
| `hands_on_medalhao.sql` | Entrega: diagnóstico da Bronze, `sp_carregar_silver`, `sp_carregar_gold` e consultas de validação |
| `scripts_professor/` | Scripts 01 a 05 fornecidos pelo professor |

**Como executar:** rode `scripts_professor/01` a `04`, nessa ordem, e depois `hands_on_medalhao.sql`.

**Resultado:**
- Silver com 25 clientes (2 e-mails inválidos e 1 corrigido), 67 vendas válidas e 5 rejeitadas: 1 cliente inexistente, 1 valor inválido, 2 valores não positivos e 1 data inválida.
- Gold com 25 linhas.
- Receita da Silver igual à da Gold: R$ 39.279,85.
- Reexecutar as procedures não duplica registros (transação com `COMMIT`/`ROLLBACK`).
