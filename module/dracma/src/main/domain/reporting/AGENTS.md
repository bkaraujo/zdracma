# domain/reporting

**Papel.** Relatórios sobre o ledger: fluxo de caixa, evolução receita/despesa, patrimônio, somas por conta/mês (`sums.zig`).

**Restrições.** Somente leitura: não altera o ledger. Puro.

**Encaixe na arquitetura.** Consumido por `application/usecases/reporting_use_case.zig` e pelas telas Início, Evolução, Patrimônio e Orçamento (e o painel Memória de cálculo).
