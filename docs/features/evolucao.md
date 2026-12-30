# Evolução

Receitas, despesas e resultado mês a mês, com total, média e percentual da receita. Clicar num valor abre os lançamentos dele, e clicar num lançamento abre a mesma gaveta do Extrato.

Os grupos do segundo nível começam fechados, como no Plano de contas; o clique no nome do grupo (ou no + / −) abre e fecha, a busca mostra tudo e sair da tela esquece o que foi aberto. Exportar leva todas as contas, abertas ou não.

No modo `client` o cálculo vem pronto do servidor; o desktop só desenha. O que é salvo na gaveta traz na resposta a tabela, o painel e a gaveta recalculados (desktop e web), sem recarregar.

Considerar planejados (marcado ao abrir) conta o planejado; Exportar grava um CSV, no desktop na pasta de Downloads (a do ambiente ou a de `user-dirs.dirs`), sem escrever por cima de um que já exista: o novo ganha `(1)`, `(2)`… A linha Resultado abre sem lançamentos próprios.

No `server`, a tela lê os totais por conta e mês do banco (`finance.account_month`), só do ano mostrado, não os lançamentos; o painel de um valor lê só os lançamentos da conta no ano. No `standalone`, o livro já está na memória.

## Código

- `module/dracma/src/main/infrastructure/ui/widgets/folding.zig`
- `module/dracma/src/main/domain/reporting/evolution.zig`
- `module/dracma/src/main/application/usecases/overview_use_case.zig`
- `module/dracma/src/main/infrastructure/ui/screens/form/evolution.zig`
- `module/dracma/src/main/infrastructure/http/server/screen_routes.zig`
- `module/dracma/src/web/evolution.js`
- `module/dracma/src/main/application/usecases/screen_reports_use_case.zig`
- `module/dracma/src/main/infrastructure/ui/screens/form/reported.zig`
- `module/dracma/src/main/infrastructure/ui/screens/form/memory.zig`
- `module/dracma/src/main/infrastructure/ui/screens/dialog/statement_drawer.zig`
- `module/dracma/src/main/infrastructure/http/client/remote_report_facade.zig`
