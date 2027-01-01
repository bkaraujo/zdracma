# domain/reporting

**Papel.** Relatórios sobre o ledger: fluxo de caixa, evolução receita/despesa, patrimônio, somas por conta/mês (`sums.zig`: das pernas, ou de `Ledger.totals` quando o livro foi lido só para um relatório, com os totais do banco).

**Restrições.** Somente leitura: não altera o ledger. Puro.

**Encaixe na arquitetura.** Consumido por `reporting.overview`, `reporting.worth` e `budget.planning` (`application/`), que dão às telas Início, Evolução, Patrimônio e Orçamento (e ao painel Memória de cálculo) o que mostram; `ReportingUseCase` só pelos testes (observado).
