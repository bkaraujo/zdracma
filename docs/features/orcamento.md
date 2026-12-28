# Orçamento

Um por ano e livro: valor previsto por conta de receita ou despesa (folha) e mês, comparado com o realizado.

No modo `client` o cálculo vem pronto do servidor; o desktop só desenha.

Copiar realizado e Limpar escrevem o ano inteiro e perguntam antes, no desktop e na web.

## Código

- `module/dracma/src/main/domain/budget/budget.zig`
- `module/dracma/src/main/application/usecases/planning_use_case.zig`
- `module/dracma/src/main/infrastructure/ui/screens/form/budget.zig`
- `module/dracma/src/main/infrastructure/http/server/screen_routes.zig`
- `module/dracma/src/web/budget.js`
- `module/dracma/src/main/application/usecases/screen_reports_use_case.zig`
- `module/dracma/src/main/infrastructure/ui/screens/form/reported.zig`
- `module/dracma/src/main/infrastructure/http/client/remote_report_facade.zig`
