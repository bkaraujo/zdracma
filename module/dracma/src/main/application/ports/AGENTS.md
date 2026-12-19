# application/ports

**Papel.** Portas de saída (driven ports): o que um caso de uso precisa de fora — `chart_repository.zig` (onde o plano de contas é guardado), `transaction_repository.zig` (lançamentos com pernas e o mês fechado) `settings_store.zig` (onde ficam as preferências) e `access_directory.zig` (usuários, livros, membros e convites, e quem é o usuário da sessão: `signIn` abre a sessão com o papel Postgres do próprio usuário; recusas voltam como `Refused` = `NotFound`, `AlreadyExists`, `Denied`; `importLegacy` traz os dados do Java na primeira entrada) e `ledger_store.zig` (onde o livro escolhido é guardado no standalone: `load` devolve a `Replica`, `persist` guarda o que os eventos de uma mudança tocaram; `Denied` quando o papel não grava). Em Zig, struct `{ context: *anyopaque, fn... }` com métodos que delegam.

**Restrições.** Só tipos de interface: nada de SQL, arquivo, HTTP ou socket. Importa apenas `domain` e `commons` (não `commons/persistence`, `web`, `protocol`).

**Encaixe na arquitetura.** O caso de uso (`../usecases/`) chama a porta; o adaptador concreto vive em `infrastructure/` (ex.: `persistence/postgres_chart_repository.zig`) e é entregue pela raiz de composição. Testes usam adaptadores em memória (`src/test/application/memory_*.zig`).
