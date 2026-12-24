# domain/budget

**Papel.** Bounded context do orçamento: um orçamento por ano, o previsto por conta de receita/despesa por mês (`budget.zig`).

**Conta que ganhou subcontas (observado).** O que ela já planejava pode ser regravado sem mudança (`save` recebe o que o ano tem); valor novo ou alterado nela é recusado.

**Restrições.** Zig puro: sem E/S, relógio, rede ou UI. Importa só `domain/shared`, outros contextos do `domain` e `commons` não ligado a web/protocolo/persistência.

**Encaixe na arquitetura.** Regras e objetos de negócio, usados por `application/usecases/budget_use_case.zig` e pelos relatórios.
