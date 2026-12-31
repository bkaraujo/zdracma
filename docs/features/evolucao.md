# Evolução

Receitas, despesas e resultado mês a mês, com total, média e percentual da receita. Clicar num valor abre os lançamentos dele, e clicar num lançamento abre a mesma gaveta do Extrato.

Os grupos do segundo nível começam fechados, como no Plano de contas; o clique no nome do grupo (ou no + / −) abre e fecha, a busca mostra tudo e sair da tela esquece o que foi aberto. Exportar leva todas as contas, abertas ou não.

No modo `client` o cálculo vem pronto do servidor; o desktop só desenha. O `standalone` lê e calcula o mesmo, sem HTTP. O que é salvo na gaveta traz na resposta a tabela, o painel e a gaveta recalculados (desktop e web), sem recarregar.

Considerar planejados (marcado ao abrir) conta o planejado; Exportar grava um CSV, no desktop na pasta de Downloads (a do ambiente ou a de `user-dirs.dirs`), sem escrever por cima de um que já exista: o novo ganha `(1)`, `(2)`… A linha Resultado abre sem lançamentos próprios.

No `server`, a tela lê os totais por conta e mês do banco (`finance.account_month`), só do ano mostrado, não os lançamentos; o painel de um valor lê só os lançamentos da conta no ano. No `standalone`, a mesma leitura, sem HTTP.

## Caminhos

Na ordem em que as funções rodam: cada passo é chamado pelo anterior, pela mesma função que chamou o anterior ou por uma fila. O build confere que cada `arquivo:função` existe (regra `code_paths`), não a ordem.

**Web** (sob `/api/v1/ledgers/{ledger}`)

- **Ver a Evolução:** `evolution.js:draw` → `GET /evolution` → `screen_routes.zig:evolution` → `overview_use_case.zig:evolution` → `overview_use_case.zig:reportOf` → `reporting/evolution/monthly.zig:evolution`
- **Abrir um valor:** `evolution.js:detail` → `GET /evolution/detail` → `screen_routes.zig:evolutionDetail` → `overview_use_case.zig:detail` → `overview_use_case.zig:entriesOf` → `sums/flows.zig:entries`
- **Exportar:** `evolution.js:exported` → `components.js:save` → `components.js:csv` (sem pedido ao servidor)

**Desktop**

- **Ver a Evolução:** `form/evolution.zig:build` → `reported.zig:get` → no `client`, `remote_report_facade.zig:read`; no `standalone`, `local_report_facade.zig:read` → `screen_reading_use_case.zig:read` → `screen_reports_use_case.zig:answer` → `overview_use_case.zig:evolution`
- **Abrir um valor:** `form/evolution.zig:detail` → `reported.zig:get` → como acima, até `overview_use_case.zig:detail`
- **Exportar:** `form/evolution.zig:exportTable` → `export_file.zig:save`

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
