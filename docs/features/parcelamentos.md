# Parcelamentos

Compras de 2 a 999 parcelas, lançadas pelo campo Parcelas do Lançar do desktop (a web não o tem). A sobra da divisão vai na primeira. O vencimento é a data da compra mais os meses da parcela.

A tela mostra o total do mês, o que falta pagar depois dele, as parcelas dos meses à frente e as compras do mês (conta, parcela, valor do mês e restante). Uma compra abre o painel do lançamento.

No modo `client` o cálculo vem pronto do servidor; o desktop só desenha. O `standalone` lê e calcula o mesmo, sem HTTP.

No `server`, a tela lê do resumo por conta e mês (`finance.account_month`) o total dos meses à frente, e das transações só as compras com parcela no mês, das quais sai o restante.

## Caminhos

Na ordem em que as funções rodam: cada passo é chamado pelo anterior, pela mesma função que chamou o anterior ou por uma fila. O build confere que cada `arquivo:função` existe (regra `code_paths`), não a ordem. *Gravar* e o fim das escritas do desktop estão nos [caminhos do extrato](extrato-e-lancamentos.md#caminhos).

**Web** (sob `/api/v1/ledgers/{ledger}`)

- **Ver os Parcelamentos:** `installments.js:draw` → `GET /installments` → `screen_routes.zig:installments` → `screen_routes.zig:partly` (lê só `entries_use_case.zig:installmentsPart`) → `entries_use_case.zig:installments` → `installment/plan/month.zig:of`
- **Abrir a compra:** `installments.js:row` → `entry.js:open`

**Desktop**

- **Ver os Parcelamentos:** `form/installments.zig:build` → `reported.zig:get` → no `client`, `remote_report_facade.zig:read`; no `standalone`, `local_report_facade.zig:read` → `screen_reading_use_case.zig:read` → `screen_reports_use_case.zig:answer` → `entries_use_case.zig:installments`
- **Abrir a compra:** `form/installments.zig:table` → `statement_drawer.zig:open`

**Lançar em parcelas** segue o caminho de Lançar do extrato; as parcelas nascem em `ledger/transaction/creation.zig:create`.

## Código

- `module/dracma/src/main/domain/ledger/installment.zig`
- `module/dracma/src/main/domain/ledger/installment/plan.zig`
- `module/dracma/src/main/infrastructure/ui/screens/form/installments.zig`
- `module/dracma/src/main/infrastructure/http/server/screen_routes.zig`
- `module/dracma/src/web/installments.js`
- `module/dracma/src/web/entry.js` (o painel que uma compra abre)
- `module/dracma/src/main/infrastructure/ui/screens/form/reported.zig`
- `module/dracma/src/main/infrastructure/http/client/remote_report_facade.zig`
