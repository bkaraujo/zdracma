# Administração

Saúde do processo (pool, threads, conexões, pedidos, avisos). Só para os CPFs de `dracma.admin.cpfs` e, no `server`, o administrador inicial. A senha é pedida de novo e o modo dura `dracma.admin.sudo_ms`.

## Código

- `module/dracma/src/main/domain/admin/`
- `module/dracma/src/main/application/usecases/admin_use_case.zig`
- `module/dracma/src/main/infrastructure/ui/screens/admin/`
- `module/dracma/src/main/infrastructure/http/server/admin_routes.zig`
- `module/dracma/src/main/infrastructure/http/server/server_probe.zig`
- `module/dracma/src/web/admin.js`
