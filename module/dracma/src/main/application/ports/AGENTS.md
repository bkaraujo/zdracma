# application/ports

**Papel.** Portas de saída (driven ports): o que um caso de uso precisa de fora — `settings_store.zig` (onde ficam as preferências) e `access_directory.zig` (usuários, livros, membros e convites, e quem é o usuário da sessão: `signIn` abre a sessão com o papel Postgres do próprio usuário; recusas voltam como `Refused` = `NotFound`, `AlreadyExists`, `Denied`; `importLegacy` traz os dados do Java na primeira entrada) `ledger_book.zig` (o livro em que uma mudança é decidida e gravada: `replica` como está, `write` grava e aplica os eventos, e devolve a `Refusal` quando o armazenamento não guardou, com o livro como estava; o `Book` da UI é o adaptador) e `shared_ledger.zig` (o livro compartilhado no servidor, com versão: `load` devolve `Replica` e versão, `loadPart` só o que uma tela mostra (`Part`: as contas, o mês fechado, os totais dos meses dela, os lançamentos que ela lista e as regras da importação), para ler e nunca gravar, `keep` grava só na versão lida, senão `Conflict`) e `health_probe.zig` (o que mede o processo para a Administração: uma `health.Sample`; o que não dá para medir vai na amostra, não como erro) e `ledger_store.zig` (onde o livro escolhido é guardado no standalone: `load` devolve a `Replica`, `persist` guarda o que os eventos de uma mudança tocaram; `Denied` quando o papel não grava, `Changed` quando outro alterou o livro, `Expired` quando a sessão terminou no servidor, `Unreachable` quando ele não responde, `Unclaimed` quando a trava do banco se perdeu). Em Zig, struct `{ context: *anyopaque, fn... }` com métodos que delegam.

**Restrições.** Só tipos de interface: nada de SQL, arquivo, HTTP ou socket. Importa apenas `domain` e `commons` (não `commons/persistence`, `web`, `protocol`).

**Encaixe na arquitetura.** O caso de uso (`../usecases/`) chama a porta; o adaptador concreto vive em `infrastructure/` (ex.: `persistence/finance_ledger.zig`) e é entregue pela raiz de composição. Testes usam adaptadores em memória (`src/test/application/memory_*.zig`).

`account_settings.zig` são as preferências guardadas com a conta do usuário da sessão: `AccountStore` (saída, campo `settings` do `AccessDirectory`) e `AccountFacade` (entrada, campo `settings` da `AccessFacade`).

`totals_keeper.zig` é a porta de saída que soma de novo os totais por mês e corrige os que diferem, um livro por transação (`infrastructure/persistence/totals_recount.zig`).

`access_facade.zig` e `admin_facade.zig` são portas de entrada das telas de acesso e da Administração: ficam aqui porque a UI (local) e `infrastructure/http/client/` as implementam, e `http/` não importa `ui/`.

`report_facade.zig` é a porta de entrada do que as telas mostram: `infrastructure/http/client/` a implementa no `client` e `ui/screens/facade/local/` no `standalone`; só o livro do aparelho é calculado pela tela. `kept_here` diz que, depois de uma gravação, a tela é recalculada aqui, sobre o livro em memória (`standalone`). Ela fala nos tipos de `usecases/screen_reports_use_case.zig`, a única porta que importa `usecases`. Em `Asked`, `again` diz que a tela já mostra o relatório e só o livro mudou.

`ledger_parts.zig` é a porta de saída do que uma tela do `standalone` lê do livro (`Part`, de `shared_ledger.zig`), nunca o livro inteiro; o adaptador é o `FinanceLedger.parts`.
