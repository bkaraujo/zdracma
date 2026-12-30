# Plano de contas

Árvore com 5 raízes fixas (ativo, passivo, patrimônio, receita, despesa). Conta financeira não tem subcontas. Conta inativa não recebe lançamento novo. Excluir conta com lançamentos pede a conta de destino.

No máximo 3 níveis, contando a raiz (limite `account.depth`, 2 abaixo dela): criar ou mover para o 4º é recusado, e a conta do 3º nível não tem o "+". Conta gravada mais fundo antes do limite continua lida, pode ser renomeada no grupo em que está ou trazida para cima.

A tela não mostra saldos. Os grupos do segundo nível começam fechados; o clique na linha abre e fecha; ao sair da tela isso é esquecido. O diálogo de excluir sempre mostra o campo da conta de destino.

No modo `client` o cálculo vem pronto do servidor; o desktop só desenha. O `standalone` lê e calcula o mesmo, sem HTTP.

No `server`, os saldos vêm do resumo por conta e mês (`finance.account_month`), mais as transações do mês até o dia pedido.

## Caminhos

Na ordem em que as funções rodam: cada passo é chamado pelo anterior, pela mesma função que chamou o anterior ou por uma fila. O build confere que cada `arquivo:função` existe (regra `code_paths`), não a ordem. *Gravar* e o fim das escritas do desktop estão nos [caminhos do extrato](extrato-e-lancamentos.md#caminhos).

**Web** (sob `/api/v1/ledgers/{ledger}`)

- **Ver o plano:** `chart.js:draw` → `GET /chart` → `screen_routes.zig:chart` → `screen_routes.zig:partly` (lê só `records_use_case.zig:chartPart`) → `records_use_case.zig:chart`
- **Criar conta:** `chart.js:form` → `POST /chart/accounts` → `screen_routes.zig:createAccount` → *gravar* → `change_use_case.zig:createAccount` → `chart_edit.zig:create`
- **Editar conta:** `chart.js:form` → `PUT /chart/accounts/{account}` → `screen_routes.zig:changeAccount` → *gravar* → `change_use_case.zig:changeAccount` → `chart_edit.zig:update`
- **Inativar ou reativar:** `chart.js:freeze` → `PUT /chart/accounts/{account}/inactive` → `screen_routes.zig:freezeAccount` → *gravar* → `change_use_case.zig:freezeAccount` → `chart_edit.zig:inactivate`
- **Excluir, movendo os lançamentos:** `chart.js:remove` → `DELETE /chart/accounts/{account}?rebase=` → `screen_routes.zig:deleteAccount` → *gravar* → `change_use_case.zig:deleteAccount` → `removal.zig:delete`

**Desktop**

- **Ver o plano:** `screens/chart.zig:build` → `reported.zig:get` → no `client`, `remote_report_facade.zig:read`; no `standalone`, `local_report_facade.zig:read` → `screen_reading_use_case.zig:read` → `screen_reports_use_case.zig:answer` → `records_use_case.zig:chart`
- **Criar ou editar conta:** `account_form.zig:save` → `actions.zig:createAccount` ou `actions.zig:changeAccount`
- **Inativar ou reativar:** `screens/chart.zig:freeze` → `actions.zig:freezeAccount`
- **Excluir:** `account_removal.zig:delete` → `actions.zig:deleteAccount`

## Código

- `module/dracma/src/main/domain/ledger/chart.zig`
- `module/dracma/src/main/domain/ledger/chart_edit.zig`
- `module/dracma/src/main/domain/ledger/removal.zig`
- `module/dracma/src/main/infrastructure/ui/screens/chart.zig`
- `module/dracma/src/main/infrastructure/http/server/screen_routes.zig`
- `module/dracma/src/web/chart.js`
- `module/dracma/src/main/infrastructure/ui/screens/form/reported.zig`
- `module/dracma/src/main/infrastructure/http/client/remote_report_facade.zig`
