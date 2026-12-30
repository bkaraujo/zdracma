# Orçamento

Um por ano e livro: valor previsto por conta de receita ou despesa (folha) e mês, comparado com o realizado.

Os grupos do segundo nível começam fechados, como no Plano de contas; o clique no nome do grupo (ou no + / −) abre e fecha (o clique num valor de grupo segue avisando que o grupo soma as contas), a busca mostra tudo e sair da tela esquece o que foi aberto. As teclas andam só pelos meses das contas à vista.

No modo `client` o cálculo vem pronto do servidor; o desktop só desenha. O `standalone` lê e calcula o mesmo, sem HTTP.

No `server`, a tela lê o realizado do ano e do anterior no resumo por conta e mês (`finance.account_month`), e nenhuma transação.

Copiar realizado e Limpar escrevem o ano inteiro e perguntam antes, no desktop e na web.

## Caminhos

Na ordem em que as funções rodam: cada passo é chamado pelo anterior, pela mesma função que chamou o anterior ou por uma fila. O build confere que cada `arquivo:função` existe (regra `code_paths`), não a ordem. *Gravar* e o fim das escritas do desktop estão nos [caminhos do extrato](extrato-e-lancamentos.md#caminhos).

**Web** (sob `/api/v1/ledgers/{ledger}`)

- **Ver o Orçamento:** `budget.js:draw` → `GET /budget` → `screen_routes.zig:budget` → `screen_routes.zig:partly` (lê só `planning_use_case.zig:budgetPart`) → `planning_use_case.zig:budget`
- **Salvar uma célula:** `budget.js:confirm` → `budget.js:save` → `PUT /budget/{year}/cells` → `screen_routes.zig:budgetCell` → *gravar* com `screen_routes.zig:budgetSaved` → `planning_use_case.zig:cell` → `change_use_case.zig:saveBudget` → `domain/budget/budget.zig:save`
- **Copiar o ano anterior:** `budget.js:tools` → `POST /budget/{year}/copy` → `screen_routes.zig:budgetCopy` → *gravar* com `screen_routes.zig:budgetSaved` → `planning_use_case.zig:copied` → `change_use_case.zig:saveBudget`
- **Limpar o ano:** `budget.js:tools` → `DELETE /budget/{year}` → `screen_routes.zig:budgetClear` → *gravar* com `screen_routes.zig:budgetSaved` → `change_use_case.zig:saveBudget`, com o ano vazio

**Desktop**

- **Ver o Orçamento:** `form/budget.zig:build` → `reported.zig:get` → no `client`, `remote_report_facade.zig:read`; no `standalone`, `local_report_facade.zig:read` → `screen_reading_use_case.zig:read` → `screen_reports_use_case.zig:answer` → `planning_use_case.zig:budget`
- **Salvar uma célula:** `form/budget.zig:save` → `actions.zig:saveBudget`
- **Copiar ou limpar:** `form/budget.zig:overlays` → `budget_write.zig:build` (confirma) → `actions.zig:saveBudget` (a cópia vem de `planning_use_case.zig:copied`)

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
