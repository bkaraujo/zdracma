# Administração

Saúde do processo (pool, threads, conexões, pedidos, avisos). Só para os CPFs de `dracma.admin.cpfs` e, no `server`, o administrador inicial. A senha é pedida de novo e o modo dura `dracma.admin.sudo_ms`.

Pausa entre recargas (web e `client`): os segundos entre dois F5 de uma sessão, para todos. Vale na hora, fica em `app.server_setting` e vem antes do `application.yaml`; outro servidor no mesmo banco a lê ao iniciar.

Duas abas. **Saúde** é o que está acima. **Manutenção** tem Recalcular totalizadores: soma de novo os lançamentos por conta e mês (movimento, parcelas e saldos), corrige o que difere em `finance.account_month` e mostra o último recálculo desde que o processo começou (livros conferidos, somas corrigidas, duração). O CRUD já mantém os totais; o botão serve para conferir ou depois de mexer no banco por fora. Soma corrigida vira aviso no log, só com contagens. No `server`, todos os livros; no `standalone`, os que o usuário grava. Uma transação por livro.

## Caminhos

Na ordem em que as funções rodam: cada passo é chamado pelo anterior, pela mesma função que chamou o anterior ou por uma fila. O build confere que cada `arquivo:função` existe (regra `code_paths`), não a ordem.

**Em toda rota de Administração:** `guard.zig:run` → `guard.zig:unfit` recusa quem não é administrador ou está fora do modo.

**Web** (sob `/api/v1`)

- **Entrar no modo:** `admin.js:ask` → `POST /admin/sudo` → `admin_routes.zig:enter` → `sessions.zig:attempt` → `access_use_case.zig:authenticate` → `sessions.zig:elevate`
- **Sair do modo:** `admin.js:banner` → `DELETE /admin/sudo` → `admin_routes.zig:leave` → `sessions.zig:lower`
- **Ver a saúde:** `admin.js:read` → `GET /admin/health` → `admin_routes.zig:health` → `admin_use_case.zig:report` → `server_probe.zig:sample` e `cards.zig:report`
- **Recalcular os totais:** `admin.js:recount` → `POST /admin/totals` → `admin_routes.zig:recount` → `recounts.zig:run` → `totals_recount.zig:recount` → `totals_recount.zig:corrected`
- **Mudar a pausa entre recargas:** `admin.js:pauseCard` → `PUT /admin/reload-pause` → `admin_routes.zig:reloadPause` → `access_use_case.zig:keepReloadPause` → `sessions.zig:setReloadPause`

**Desktop**

- **Entrar no modo:** `password.zig:build` → `admin/requests.zig:perform`
- **Recalcular:** `maintenance.zig:overlay` → `admin/requests.zig:perform`
- **Mudar a pausa e gerar código (só no `client`):** `pause.zig:build` ou `signup.zig:build` → `admin/requests.zig:perform`
- **Daí em diante:** `admin/requests.zig:perform` → no `client`, `remote_admin_facade.zig:enter`, `remote_admin_facade.zig:report` e as demais; no `standalone`, `local_admin_facade.zig:enter`, `local_admin_facade.zig:report` (com `standalone_probe.zig:sample`) e `local_admin_facade.zig:recount`

## Código

- `module/dracma/src/main/application/admin/`
- `module/dracma/src/main/application/usecases/admin_use_case.zig`
- `module/dracma/src/main/application/usecases/recounts.zig`
- `module/dracma/src/main/infrastructure/persistence/totals_recount.zig`
- `module/dracma/src/main/infrastructure/ui/screens/admin/`
- `module/dracma/src/main/infrastructure/http/server/admin_routes.zig`
- `module/dracma/src/main/infrastructure/http/server/server_probe.zig`
- `module/dracma/src/web/admin.js`
