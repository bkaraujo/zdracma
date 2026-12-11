# Orientações

## GObject só no client

- GObject/GLib vivem **apenas** em `module/commons/src/main/gtk/` (o binding de GTK 4 e `gtk/gobject.zig`) e no `client`.
- `server` e o resto de `commons` (logger, pool, protocolo HTTP, persistência, `lang`, serializer) são **Zig puro**: sem `GObject`, `GMutex`, `GCond`, `GPtrArray`, `g_*`.
- Ponto de extensão = struct com vtable (`{ context, fn }`), como o `Channel` do logger e o `Driver` do pool; não uma interface GObject.
- Sincronização com `std.Io.Mutex` / `std.Io.Condition` (recebe `io`), ou `pthread` do libc quando não há `io` (logger).
- Erros com `!T`; alocação com `std.mem.Allocator` explícito.
- A regra `layer` do `build.conf` já impede `server` e `commons/lang` de importar `commons/gtk`; não a afrouxe.
- Cobertura de ramos em 100% (`coverage` do `build.conf`): toda mudança fecha com `zig build test` verde.

## Commit e push

- Pedidos de commit/push são delegados ao subagente `git-commit` (Haiku): informar quais mudanças entram, se faz push e para qual branch/remote.
- Se houver outro trabalho no pedido, delegar só depois de concluí-lo e conferi-lo.
