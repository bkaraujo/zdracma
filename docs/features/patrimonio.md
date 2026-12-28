# Patrimônio

Saldos de ativo e passivo por mês (só o realizado), composição do ativo e memória de cálculo de cada valor. Patrimônio líquido = ativo − passivo.

A tela não exporta, e a tabela não repete o patrimônio líquido numa linha: ele está nos cartões e nas barras.

No modo `client` o cálculo vem pronto do servidor; o desktop só desenha.

## Código

- `module/dracma/src/main/domain/reporting/net_worth.zig`
- `module/dracma/src/main/application/usecases/worth_use_case.zig`
- `module/dracma/src/main/infrastructure/ui/screens/form/net_worth.zig`
- `module/dracma/src/main/infrastructure/http/server/screen_routes.zig`
- `module/dracma/src/web/net_worth.js`
- `module/dracma/src/main/application/usecases/screen_reports_use_case.zig`
- `module/dracma/src/main/infrastructure/ui/screens/form/reported.zig`
- `module/dracma/src/main/infrastructure/http/client/remote_report_facade.zig`
