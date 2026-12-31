# Início

Entradas e saídas das contas de banco e dinheiro por mês. Cartão entra quando a fatura é paga; transferência entre contas de dinheiro não conta.

No modo `client` o cálculo vem pronto do servidor; o desktop só desenha. O `standalone` lê e calcula o mesmo, sem HTTP.

No `server`, a tela lê só as transações das contas de banco e dinheiro nos meses mostrados. O resumo por conta e mês não serve aqui: não diz qual movimento é transferência entre contas de dinheiro.

## Caminhos

Na ordem em que as funções rodam: cada passo é chamado pelo anterior, pela mesma função que chamou o anterior ou por uma fila. O build confere que cada `arquivo:função` existe (regra `code_paths`), não a ordem.

**Web** (sob `/api/v1/ledgers/{ledger}`)

- **Ver o Início:** `home.js:draw` → `GET /home` → `screen_routes.zig:home` → `screen_routes.zig:partly` (lê só `overview_use_case.zig:homePart`) → `overview_use_case.zig:home` → `cash_flow/monthly.zig:cashFlow`

**Desktop**

- **Ver o Início:** `start.zig:build` → `reported.zig:get` → no `client`, `remote_report_facade.zig:read`; no `standalone`, `local_report_facade.zig:read` → `screen_reading_use_case.zig:read` → `screen_reports_use_case.zig:answer` → `overview_use_case.zig:home`

## Código

- `module/dracma/src/main/domain/reporting/cash_flow.zig`
- `module/dracma/src/main/application/usecases/overview_use_case.zig`
- `module/dracma/src/main/infrastructure/ui/screens/form/start.zig`
- `module/dracma/src/main/infrastructure/http/server/screen_routes.zig`
- `module/dracma/src/web/home.js`
- `module/dracma/src/main/application/usecases/screen_reports_use_case.zig`
- `module/dracma/src/main/infrastructure/ui/screens/form/reported.zig`
- `module/dracma/src/main/infrastructure/http/client/remote_report_facade.zig`
