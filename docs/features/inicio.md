# Início

Entradas e saídas das contas de banco e dinheiro por mês. Cartão entra quando a fatura é paga; transferência entre contas de dinheiro não conta.

No modo `client` o cálculo vem pronto do servidor; o desktop só desenha.

No `server`, a tela lê só as transações das contas de banco e dinheiro nos meses mostrados. O resumo por conta e mês não serve aqui: não diz qual movimento é transferência entre contas de dinheiro.

## Código

- `module/dracma/src/main/domain/reporting/cash_flow.zig`
- `module/dracma/src/main/application/usecases/overview_use_case.zig`
- `module/dracma/src/main/infrastructure/ui/screens/form/start.zig`
- `module/dracma/src/main/infrastructure/http/server/screen_routes.zig`
- `module/dracma/src/web/home.js`
- `module/dracma/src/main/application/usecases/screen_reports_use_case.zig`
- `module/dracma/src/main/infrastructure/ui/screens/form/reported.zig`
- `module/dracma/src/main/infrastructure/http/client/remote_report_facade.zig`
