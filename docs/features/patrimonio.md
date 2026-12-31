# Patrimônio

Saldos de ativo e passivo por mês (só o realizado), composição do ativo e memória de cálculo de cada valor. Patrimônio líquido = ativo − passivo.

No painel do valor clicado, clicar num lançamento abre a mesma gaveta do Extrato.

Os grupos do segundo nível começam fechados, como no Plano de contas; o clique no nome do grupo (ou no + / −) abre e fecha, a busca mostra tudo e sair da tela esquece o que foi aberto.

A tela não exporta, e a tabela não repete o patrimônio líquido numa linha: ele está nos cartões e nas barras.

No modo `client` o cálculo vem pronto do servidor; o desktop só desenha. O `standalone` lê e calcula o mesmo, sem HTTP.

No `server`, a tela lê os totais por conta e mês do banco (`finance.account_month`) só do ano mostrado, e o saldo de antes dele já somado, não os lançamentos; o painel de um valor lê só os lançamentos da conta no ano. No `standalone`, a mesma leitura, sem HTTP.

## Caminhos

Na ordem em que as funções rodam: cada passo é chamado pelo anterior, pela mesma função que chamou o anterior ou por uma fila. O build confere que cada `arquivo:função` existe (regra `code_paths`), não a ordem.

**Web** (sob `/api/v1/ledgers/{ledger}`)

- **Ver o Patrimônio:** `net_worth.js:draw` → `GET /net-worth` → `screen_routes.zig:netWorth` → `worth_use_case.zig:netWorth` → `worth_use_case.zig:reportOf` → `reporting/net_worth/monthly.zig:netWorth`
- **Abrir a memória de um valor:** `net_worth.js:memory` → `GET /net-worth/memory` → `screen_routes.zig:netWorthMemory` → `worth_use_case.zig:memory` → `worth_use_case.zig:entriesOf` → `sums/flows.zig:entries`

**Desktop**

- **Ver o Patrimônio:** `form/net_worth.zig:build` → `reported.zig:get` → no `client`, `remote_report_facade.zig:read`; no `standalone`, `local_report_facade.zig:read` → `screen_reading_use_case.zig:read` → `screen_reports_use_case.zig:answer` → `worth_use_case.zig:netWorth`
- **Abrir a memória de um valor:** `form/net_worth.zig:detail` → `reported.zig:get` → como acima, até `worth_use_case.zig:memory`

## Código

- `module/dracma/src/main/infrastructure/ui/widgets/folding.zig`
- `module/dracma/src/main/domain/reporting/net_worth.zig`
- `module/dracma/src/main/application/usecases/worth_use_case.zig`
- `module/dracma/src/main/infrastructure/ui/screens/form/net_worth.zig`
- `module/dracma/src/main/infrastructure/http/server/screen_routes.zig`
- `module/dracma/src/web/net_worth.js`
- `module/dracma/src/main/application/usecases/screen_reports_use_case.zig`
- `module/dracma/src/main/infrastructure/ui/screens/form/reported.zig`
- `module/dracma/src/main/infrastructure/http/client/remote_report_facade.zig`
