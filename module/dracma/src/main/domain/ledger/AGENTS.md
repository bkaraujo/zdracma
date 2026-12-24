# domain/ledger

**Papel.** Núcleo contábil: `ledger.zig` (raiz de um dono), `chart.zig` (plano de contas em árvore sob 5 raízes), `chart_edit.zig` e `removal.zig` (criar/editar/inativar/excluir contas), transações e pernas (`transaction`, `create`, `update`, `reversal`, `revision`), parcelamentos, fechamento de mês (`closing`: o que o mês fechado recusa, pelas datas de antes e pelas novas, e o mês que se pode fechar), consultas e extrato.

**Restrições.** Puro e determinístico. Cada regra só decide (devolve `Outcome`/`Refusal`) e quem chama escreve. Sem E/S; sem importar `application`, `infrastructure`, `commons/web|protocol|persistence`.

**Profundidade e sequência (observado).** `chart_edit` recusa (`account.depth.max`) criar ou mover conta para mais de `chart.depth_max` (32) níveis abaixo da raiz; o que já foi gravado mais fundo é lido, renomeado e trazido para cima. Por isso o plano é percorrido sem recursão (`Chart.ordered`): a pilha de uma fibra do servidor tem 512 KiB. A sequência da conta nova é a maior mais um, ou a primeira livre quando a última (`u32`) já foi usada.

**Encaixe na arquitetura.** Coração do domínio; `application/usecases/ledger_use_case.zig` o orquestra. O plano de contas lido do banco vira um `Chart` por `infrastructure/persistence/chart_assembler.zig`.
