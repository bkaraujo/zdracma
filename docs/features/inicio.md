# Início

Entradas e saídas das contas de banco e dinheiro por mês. Cartão entra quando a fatura é paga; transferência entre contas de dinheiro não conta.

No modo `client` o cálculo vem pronto do servidor; o desktop só desenha.

## Código

- `module/dracma/src/main/domain/reporting/cash_flow.zig`
- `module/dracma/src/main/application/usecases/overview_use_case.zig`
- `module/dracma/src/main/infrastructure/ui/screens/form/start.zig`
- `module/dracma/src/main/infrastructure/http/server/screen_routes.zig`
- `module/dracma/src/web/home.js`
- `module/dracma/src/main/application/usecases/screen_reports_use_case.zig`
- `module/dracma/src/main/infrastructure/ui/screens/form/reported.zig`
- `module/dracma/src/main/infrastructure/http/client/remote_report_facade.zig`
