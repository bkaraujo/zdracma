# Evolução

Receitas, despesas e resultado mês a mês, com total, média e percentual da receita. Clicar num valor abre os lançamentos dele.

No modo `client` o cálculo vem pronto do servidor; o desktop só desenha.

Considerar planejados (marcado ao abrir) conta o planejado; Exportar grava um CSV, no desktop na pasta de Downloads (a do ambiente ou a de `user-dirs.dirs`), sem escrever por cima de um que já exista: o novo ganha `(1)`, `(2)`… A linha Resultado abre sem lançamentos próprios.

## Código

- `module/dracma/src/main/domain/reporting/evolution.zig`
- `module/dracma/src/main/application/usecases/overview_use_case.zig`
- `module/dracma/src/main/infrastructure/ui/screens/form/evolution.zig`
- `module/dracma/src/main/infrastructure/http/server/screen_routes.zig`
- `module/dracma/src/web/evolution.js`
- `module/dracma/src/main/application/usecases/screen_reports_use_case.zig`
- `module/dracma/src/main/infrastructure/ui/screens/form/reported.zig`
- `module/dracma/src/main/infrastructure/http/client/remote_report_facade.zig`
