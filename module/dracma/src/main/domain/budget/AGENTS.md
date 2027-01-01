# domain/budget

**Papel.** Bounded context do orçamento: um orçamento por ano, o previsto por conta de receita/despesa por mês. Aqui fica o que um orçamento pode ter (`rules.zig`); os orçamentos do livro são `ledger.budgets`.

**Conta que ganhou subcontas (observado).** O que ela já planejava pode ser regravado sem mudança (`save` recebe o que o ano tem); valor novo ou alterado nela é recusado.

**Restrições.** Zig puro: sem E/S, relógio, rede ou UI. Importa só `domain/shared`, `domain/ledger` e `commons` não ligado a web/protocolo/persistência.

**Encaixe na arquitetura.** Regras e objetos de negócio, usados por `application/ledger/change.zig` (gravar) e `planning_use_case.zig` (a tela); `BudgetUseCase` só pelos testes (observado).
