# Extrato e lançamentos

Partidas dobradas: 2 ou mais pernas, entra = sai. O extrato mostra as contas com extrato por mês ou ano, com saldo inicial, pendente e final.

- Estorno e reembolso saem da compra original e não passam do valor dela.
- Uma linha abre o painel do lançamento (desktop e web): ver, Editar e Salvar, pernas, Estornar, devoluções, Excluir e anotação.
- No painel e no Lançar, a lista de contas é a árvore toda; só conta do 3º nível (raiz › grupo › conta) pode ser escolhida. O que se digita filtra ao vivo e mantém os grupos acima do que achou; achar um grupo mostra o que está nele. A conta de outro nível já gravada num lançamento continua nele enquanto não for trocada.
- Mês fechado recusa criar, alterar ou remover o que tem data efetiva até o fim dele.

No modo `client` o cálculo vem pronto do servidor; o desktop só desenha. O `standalone` lê e calcula o mesmo, sem HTTP. Salvar, Estornar e Excluir trazem na resposta a tela e a gaveta recalculadas (desktop e web), sem recarregar.

No `server`, o Extrato tira o saldo inicial do resumo por conta e mês (`finance.account_month`) e lê só as transações do mês; o painel do lançamento lê só ele, as contas e os projetos.

## Caminhos

Do pedido até o banco, na ordem das chamadas. O build confere que cada `arquivo:função` existe (regra `code_paths`), não a ordem.

**Web** (as rotas ficam sob `/api/v1/ledgers/{ledger}`)

- **Ver o Extrato:** `web/statement.js:draw` → `GET /statement` → `screen_routes.zig:statement` → `screen_routes.zig:partly` (lê só `entries_use_case.zig:statementPart`) → `server_ledger.zig:loadPart` → `entries_use_case.zig:statement` → `ledger/statement/view.zig:scoped`
- **Abrir o painel:** `entry.js:open` → `GET /transactions/{transaction}` → `screen_routes.zig:detail` → `drawer_use_case.zig:of`
- **Lançar:** `web/statement.js:launch` → `POST /transactions` → `screen_routes.zig:launch` → `entries_use_case.zig:launched` → *gravar* com `change_use_case.zig:createTransaction` → `ledger/transaction/creation.zig:create`
- **Salvar:** `entry.js:save` → `PUT /transactions/{transaction}` → `screen_routes.zig:edit` → *gravar* com `screen_routes.zig:drawn` → `drawer_use_case.zig:edited` → `change_use_case.zig:changeTransaction` → `ledger/transaction/update.zig:update`
- **Estornar e desfazer:** `entry.js:reverse` → `POST /transactions/{transaction}/reversals` → `screen_routes.zig:reversal` → *gravar* com `screen_routes.zig:drawn` → `screen_routes.zig:reversed` → `drawer_use_case.zig:reversing` ou `drawer_use_case.zig:undoing` → `change_use_case.zig:reverseTransaction` → `ledger/transaction/reversal.zig:reverse`
- **Excluir:** `web/statement.js:confirmDelete` ou `entry.js:remove` → `DELETE /transactions/{transaction}` → `screen_routes.zig:remove` → *gravar* com `change_use_case.zig:deleteTransaction` → `ledger/transaction/creation.zig:delete`
- ***Gravar*, comum a todas:** `screen_routes.zig:changed` abre a transação, chama o caso de uso, grava com `server_ledger.zig:keep` e responde com as telas recalculadas por `kept_views.zig:answer`

**Desktop**

- **Ver o Extrato:** `form/statement.zig:build` → `reported.zig:get` → no `client`, `remote_report_facade.zig:read`; no `standalone`, `local_report_facade.zig:read` → `screen_reading_use_case.zig:read` → `screen_reports_use_case.zig:answer` → `entries_use_case.zig:statement`
- **Lançar:** `entry_form.zig:save` → `entries_use_case.zig:launched` → `entry_writes.zig:create`
- **Salvar:** `statement_drawer.zig:save` → `entry_edit.zig:save` → `entry_writes.zig:change`
- **Estornar e desfazer:** `statement_drawer.zig:reverse` ou `statement_drawer.zig:undo` → `drawer_use_case.zig:reversing` ou `drawer_use_case.zig:undoing` → `entry_writes.zig:reverse`
- **Excluir:** `entry_removal.zig:build` → `entry_writes.zig:remove`
- **Daí em diante, comum a todas:** `shell/actions.zig:createTransaction`, `shell/actions.zig:changeTransaction`, `shell/actions.zig:reverseTransaction` ou `shell/actions.zig:deleteTransaction` → a função de mesmo nome do caso de uso, como na web → `shell/book.zig:write`

## Código

- `module/dracma/src/main/domain/ledger/`
- `module/dracma/src/main/application/usecases/entries_use_case.zig`
- `module/dracma/src/main/application/usecases/change_use_case.zig`
- `module/dracma/src/main/infrastructure/ui/screens/form/statement.zig`
- `module/dracma/src/main/infrastructure/http/server/screen_routes.zig`
- `module/dracma/src/web/statement.js`
- `module/dracma/src/main/application/usecases/drawer_use_case.zig`
- `module/dracma/src/web/entry.js`
- `module/dracma/src/main/infrastructure/ui/screens/form/reported.zig`
- `module/dracma/src/main/infrastructure/http/client/remote_report_facade.zig`
- `module/dracma/src/main/infrastructure/http/client/screen_views.zig`
- `module/dracma/src/main/infrastructure/http/server/kept_views.zig`
