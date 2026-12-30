# Administração

Saúde do processo (pool, threads, conexões, pedidos, avisos). Só para os CPFs de `dracma.admin.cpfs` e, no `server`, o administrador inicial. A senha é pedida de novo e o modo dura `dracma.admin.sudo_ms`.

Pausa entre recargas (web e `client`): os segundos entre dois F5 de uma sessão, para todos. Vale na hora, fica em `app.server_setting` e vem antes do `application.yaml`; outro servidor no mesmo banco a lê ao iniciar.

## Código

- `module/dracma/src/main/domain/admin/`
- `module/dracma/src/main/application/usecases/admin_use_case.zig`
- `module/dracma/src/main/infrastructure/ui/screens/admin/`
- `module/dracma/src/main/infrastructure/http/server/admin_routes.zig`
- `module/dracma/src/main/infrastructure/http/server/server_probe.zig`
- `module/dracma/src/web/admin.js`
