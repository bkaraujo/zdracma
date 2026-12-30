# Projetos

Planejamento sem datas: projetos, grupos e itens com valor esperado. O vínculo é pela perna do lançamento, então uma compra pode servir a mais de um projeto. Projeto arquivado não muda.

O clique num item o edita. Arquivar pergunta num diálogo. O grupo do projeto é escolhido numa fileira de botões.

No modo `client` o cálculo vem pronto do servidor; o desktop só desenha. O `standalone` lê e calcula o mesmo, sem HTTP.

No `server`, a tela lê só as transações ligadas aos itens (do projeto aberto, ou de todos na lista). O resumo por conta e mês não separa por item.

## Caminhos

Na ordem em que as funções rodam: cada passo é chamado pelo anterior, pela mesma função que chamou o anterior ou por uma fila. O build confere que cada `arquivo:função` existe (regra `code_paths`), não a ordem. *Gravar* e o fim das escritas do desktop estão nos [caminhos do extrato](extrato-e-lancamentos.md#caminhos).

**Web** (sob `/api/v1/ledgers/{ledger}`)

- **Ver os Projetos:** `projects.js:draw` → `GET /projects` → `screen_routes.zig:projectList` → `records_use_case.zig:projects`; o escolhido, `GET /projects/{project}` → `screen_routes.zig:projectOne` → `records_use_case.zig:project`. Os dois usam `projects/report.zig:report`
- **Salvar projeto:** `projects.js:projectForm` → `projects.js:send` → `POST /projects` (`screen_routes.zig:createProject`) ou `PUT /projects/{project}` (`screen_routes.zig:changeProject`) → *gravar* → `change_use_case.zig:saveProject` → `project.zig:save`
- **Criar grupo:** `projects.js:groupForm` → `projects.js:send` → `POST /project-groups` → `screen_routes.zig:createGroup` → *gravar* → `change_use_case.zig:saveGroup` → `project.zig:saveGroup`
- **Salvar item:** `projects.js:itemForm` → `projects.js:send` → `POST /projects/{project}/items` (`screen_routes.zig:createItem`) ou `PUT /projects/{project}/items/{item}` (`screen_routes.zig:changeItem`) → *gravar* → `change_use_case.zig:saveItem` → `item.zig:create` ou `item.zig:update`
- **Arquivar ou reabrir:** `projects.js:archive` (arquivar passa antes por `projects.js:confirmArchive`) → `PUT /projects/{project}/archived` → `screen_routes.zig:archiveProject` → *gravar* → `change_use_case.zig:archiveProject` → `project.zig:archive` ou `project.zig:reopen`

**Desktop**

- **Ver os Projetos:** `projects.zig:build` (a lista) e `projects.zig:shownProject` (o escolhido) → `reported.zig:get` → no `client`, `remote_report_facade.zig:read`; no `standalone`, `local_report_facade.zig:read` → `screen_reading_use_case.zig:read` → `screen_reports_use_case.zig:answer`
- **Salvar projeto, grupo ou item:** `projects.zig:overlays` → `project_form.zig:build` → `actions.zig:saveProject`, `actions.zig:saveGroup` ou `actions.zig:saveItem`
- **Arquivar:** `projects.zig:overlays` → `projects.zig:confirmed` → `project_archive.zig:build`; confirmado, `actions.zig:archiveProject`
- **Reabrir:** `projects.zig:act` → `actions.zig:archiveProject`

## Código

- `module/dracma/src/main/domain/projects/`
- `module/dracma/src/main/application/usecases/records_use_case.zig`
- `module/dracma/src/main/infrastructure/ui/screens/form/projects.zig`
- `module/dracma/src/main/infrastructure/http/server/screen_routes.zig`
- `module/dracma/src/web/projects.js`
- `module/dracma/src/main/infrastructure/ui/screens/form/reported.zig`
- `module/dracma/src/main/infrastructure/http/client/remote_report_facade.zig`
