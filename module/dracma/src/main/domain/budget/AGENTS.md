# domain/budget

**Papel.** Bounded context do orçamento: um orçamento por ano, o previsto por conta de receita/despesa por mês (`budget.zig`).

**Restrições.** Zig puro: sem E/S, relógio, rede ou UI. Importa só `domain/shared`, outros contextos do `domain` e `commons` não ligado a web/protocolo/persistência.

**Encaixe na arquitetura.** Regras e objetos de negócio, usados por `application/usecases/budget_use_case.zig` e pelos relatórios.
