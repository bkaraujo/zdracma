# Orientações

Ao responder uma pergunta evite explicações longas. Seja conciso e sucinto.

## Servidores MCP

Todos os comandos referentes a edição de código-fonte, e scripts `build/worktree` devem ser executado pelo MCP da IDE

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

## Antes de começar qualquer mudança de código

O snapshot de `git status` do início da sessão fica velho: o usuário (IDE) ou outra sessão pode editar arquivos no meio da conversa.
Antes de criar branch ou editar o primeiro arquivo, sempre:

1. Rodar `git status --short` agora (não confiar no snapshot) e `git stash list`.
2. Se houver alteração que não é sua (modificada, staged ou nova): **parar e perguntar** ao usuário antes de qualquer edição — não
   criar branch por cima, não misturar com o trabalho novo. Sugerir: commit/stash do usuário, ou `git worktree` separado.
3. Só começar com a árvore limpa (ou com a decisão explícita do usuário) e com o build compilando no ponto de partida
   (`mvn -q -o compile`).
4. Antes de rodar testes ou commitar, rodar `git status --short` de novo e conferir que só há arquivos seus.
5. Sugira trabalhar em worktree separado, criado com o script (nunca com `git worktree add` direto):
   `build/worktree/setup.sh <branch>`. Ele cria, a partir do `master`, a branch, o worktree `build/worktree/<branch>` e o
   schema `<branch>`. O nome não aceita `/` (só `a-z`, `0-9`, `-`, `_`).

## Encerrar um worktree

Somente após o merge na `master`, e a pedido do usuário: `build/worktree/teardown.sh <branch>`, a partir do checkout principal.
Remove worktree, schema e branch; recusa se a branch não estiver na `master` ou houver alteração não commitada. Não contorne a
recusa nem remova manualmente.