# application/budget

**API pública.** `application/budget.zig`, com o namespace `budget.planning`. Os arquivos de `budget/` são privados (regra `layer`).

- `budget.planning` (`planning/`): o Orçamento do ano: linhas de receita e despesa com meses, total e realizado do ano anterior, resultado e cartões, com o realizado do ano; e o orçamento inteiro do ano que uma célula, a cópia do realizado anterior ou o Limpar gravam.
- `BudgetUseCase` (`use_case.zig`): lê e grava os orçamentos de um livro em memória, sem evento; só os testes o usam (observado): as telas e as rotas passam por `planning` e por `ledger.ChangeUseCase`.
