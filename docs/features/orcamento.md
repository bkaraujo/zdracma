# Orçamento

Um por ano e livro: valor previsto por conta de receita ou despesa (folha) e mês, comparado com o realizado.

Os grupos do segundo nível começam fechados, como no Plano de contas; o clique no nome do grupo (ou no + / −) abre e fecha (o clique num valor de grupo segue avisando que o grupo soma as contas), a busca mostra tudo e sair da tela esquece o que foi aberto. As teclas andam só pelos meses das contas à vista.

No modo `client` o cálculo vem pronto do servidor; o desktop só desenha.

No `server`, a tela lê o realizado do ano e do anterior no resumo por conta e mês (`finance.account_month`), e nenhuma transação.

Copiar realizado e Limpar escrevem o ano inteiro e perguntam antes, no desktop e na web.

## Código

- `module/dracma/src/main/infrastructure/ui/widgets/folding.zig`
- `module/dracma/src/main/domain/budget/budget.zig`
- `module/dracma/src/main/application/usecases/planning_use_case.zig`
- `module/dracma/src/main/infrastructure/ui/screens/form/budget.zig`
- `module/dracma/src/main/infrastructure/http/server/screen_routes.zig`
- `module/dracma/src/web/budget.js`
- `module/dracma/src/main/application/usecases/screen_reports_use_case.zig`
- `module/dracma/src/main/infrastructure/ui/screens/form/reported.zig`
- `module/dracma/src/main/infrastructure/http/client/remote_report_facade.zig`
