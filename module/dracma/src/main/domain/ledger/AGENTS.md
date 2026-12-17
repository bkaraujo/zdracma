# domain/ledger

**Papel.** Núcleo contábil: `ledger.zig` (raiz de um dono), `chart.zig` (plano de contas em árvore sob 5 raízes), `chart_edit.zig` e `removal.zig` (criar/editar/inativar/excluir contas), transações e pernas (`transaction`, `create`, `update`, `reversal`, `revision`), parcelamentos, fechamento de mês (`closing`), consultas e extrato.

**Restrições.** Puro e determinístico. Cada regra só decide (devolve `Outcome`/`Refusal`) e quem chama escreve. Sem E/S; sem importar `application`, `infrastructure`, `commons/web|protocol|persistence`.

**Encaixe na arquitetura.** Coração do domínio; `application/usecases/ledger_use_case.zig` o orquestra. O plano de contas lido do banco vira um `Chart` por `infrastructure/persistence/chart_assembler.zig`.
