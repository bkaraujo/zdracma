# domain/ledger

**API pública.** `domain/ledger.zig`: `ledger.Ledger` direto e um namespace por assunto (`ledger.chart`, `ledger.kind`, `ledger.transaction`, `ledger.installment`). `<assunto>.zig` é a interface de `<assunto>/`; tipos com métodos ficam em `types.zig`, que aponta para as funções dos outros arquivos.

**Papel.** Núcleo contábil: `types.zig` e `book.zig` (`Ledger`, a raiz de um dono), `chart/` (plano de contas em árvore sob 5 raízes: `tree.zig` lê, `writing.zig` grava, `edit.zig` e `removal.zig` decidem criar/editar/inativar/excluir contas), `kind.zig` (tipos de conta), `transaction/` (transações e pernas: `creation`, `update`, `reversal` e `revision` decidem; `check` tem as regras dos textos e das pernas; `marks` acerta o que se grava), `installment/` (parcelas de uma compra; `plan/` as vê de um mês), fechamento de mês (`closing`: o que o mês fechado recusa, pelas datas de antes e pelas novas, e o mês que se pode fechar; `daysRefusal`: os dias do lançamento e das pernas ficam nos anos 1 a 9999, em criar, editar, estornar e no que vem de fora; `allowSent`: o que vem de fora e só muda estornos e devoluções depois do mês fechado segue a regra do estorno, o resto a da edição), consultas e extrato.

**Restrições.** Puro e determinístico. Cada regra só decide (devolve `Outcome`/`Refusal`) e quem chama escreve. Sem E/S; sem importar `application`, `infrastructure`, `commons/web|protocol|persistence`.

**Profundidade e sequência.** Pedido do dono (29/12/2026): não há 4º nível de conta, e só conta do 3º pode ser escolhida num lançamento (`Chart.pickable`; é a lista que limita, o razão ainda aceita as outras, que já têm lançamentos). `chart.edit` recusa (`account.depth.max`) criar ou mover conta para mais de `chart.depth_max` (2) níveis abaixo da raiz (`hasRoom`); o que já foi gravado mais fundo é lido, renomeado e trazido para cima. Por isso o plano é percorrido sem recursão (`Chart.ordered`): a pilha de uma fibra do servidor tem 512 KiB. A sequência da conta nova é a maior mais um, ou a primeira livre quando a última (`u32`) já foi usada (observado).

**Pernas (observado).** Um lançamento tem de 2 a `check.legs_max` (10.000) pernas (`transaction.splits.min`/`max`): cabem 999 parcelas divididas em contas, os estornos e as devoluções. As regras por parcela (`check.balances`, `check.uneven`) trabalham sobre uma única cópia ordenada das pernas, nunca uma cópia por perna.

**Cartão (observado).** `chart.edit.update` mantém o dia de fechamento e o de vencimento gravados quando a edição não os traz (o formulário de conta não os pergunta).

**Edição e estorno (observado).** Perna mandada sem item fica sem projeto; só a que volta com o mesmo id da gravada mantém o item (`marks.resolve`), e os estornos e devoluções acompanham a perna que desfazem. Editar, reenviar parcela, estornar ou excluir lançamento que toca projeto arquivado é recusado (`project.archived`), como excluir conta que tem item dele. Parcelas estornadas e devoluções somadas não passam do valor da compra (`transaction.refund.over`). A perna da devolução que sai da conta do item traz no memo o item devolvido; a gravada sem memo é lida como devolução de item nenhum (`""`): é recusada (`transaction.refund.item`) ao refazer as devoluções, nunca descartada em silêncio, e pode ser desfeita na gaveta.

**Parcelamentos (observado).** `installment.plan` soma todas as pernas das parcelas que caem no mês: parcela dividida em contas e duas parcelas no mesmo mês contam inteiras; o número mostrado é o da última.

**Ciclo de pais (observado).** `Chart.put` nunca deixa uma conta abaixo dela mesma: a que foi gravada assim fica sob a raiz do seu tipo, para os percursos da árvore sempre terminarem.

**Encaixe na arquitetura.** Coração do domínio; `application/usecases/change_use_case.zig` o orquestra. O plano de contas lido do banco vira um `Chart` por `infrastructure/persistence/chart_assembler.zig`.
