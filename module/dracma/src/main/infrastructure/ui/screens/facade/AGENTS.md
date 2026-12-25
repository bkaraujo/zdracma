# infrastructure/ui/screens/facade

Facades das telas (porta de entrada da `application`) e o espelho que a tela lê. A tela só enxerga estes tipos; quem monta a aplicação (`standalone.zig`, `client_mode.zig`) escolhe a implementação e a entrega a `ui/run.zig: runWith` (`Facades`).

| Arquivo | Papel |
|---|---|
| `chart_facade.zig` | Porta do Plano de contas: `list`, `create`, `change`, `freeze`, `remove`. Struct `{ context, fn... }`. Escrita devolve `?Refusal` (regra do domínio recusou) ou erro (armazenamento). `Entry = ChartEntry` do caso de uso; `Spec = chart_edit.CreateSpec`. |
| `entry_facade.zig` | Porta do Extrato e do diálogo Lançar: `list` (lançamentos + mês fechado, `Entries` do caso de uso), `create`, `change`, `reverse`, `remove`. Specs do domínio (`create.CreateSpec`, `update.UpdateSpec`, `reversal.ReverseSpec`). Ids de conta são os da `ChartFacade`. |
| `local/local_chart_facade.zig` | Implementação sem HTTP: **a cada chamada recarrega o plano** (`loadChart`; com o `Cache` de `local/cache.zig`, só na primeira ou passado o `ttl_ms`) e chama o `LedgerUseCase`. Usada em `standalone`; o `server` não a usa (não importa `ui`, regra `layer`): chama o caso de uso direto. |
| `local/local_entry_facade.zig` | Idem para os lançamentos: **a cada chamada recarrega plano + lançamentos + mês fechado** (`loadLedger`). |
| `mirror.zig` | `Mirror`: cópia num `Ledger` (`ledger`) que as telas leem. Do plano viajam id, pai, nome, tipo e inativo; com `entries` (a `EntryFacade`), também os lançamentos e o mês fechado. Escritas passam pela facade e marcam `stale`; o próximo frame lista de novo. Erro de armazenamento (ou escrita de lançamento sem `entries`) vira `Refusal.rule("storage.unavailable")`. |
| `settings_facade.zig`, `local/local_settings_facade.zig` | Configuração (mesmo padrão). |
| `application/ports/admin_facade.zig`, `local/local_admin_facade.zig` | Administração: quanto falta do modo administrador, entrar com a senha digitada de novo, sair, e a saúde pronta para mostrar. A local guarda o modo em memória e confere a senha abrindo uma conexão com o papel do usuário; a do client é `infrastructure/http/client/remote_admin_facade.zig`. Fora do modo, o relatório volta como `admin.sudo.required`. |
| `application/ports/access_facade.zig`, `local/local_access_facade.zig` | Telas de acesso: `claim` (`Reach`: `ready`, `in_use` com a trava do banco, `offline` com o servidor fora do ar), entrar/sair, criar usuário, livros, convites, membros. A do modo client é `infrastructure/http/client/remote_access_facade.zig`. Escrita devolve `?Refusal`; erro de armazenamento vira `storage.unavailable`, ou `storage.unclaimed` sem a trava do banco (logado), lista que falha sobe como erro. A local chama o `AccessUseCase`; `Claim` opcional (no standalone, `startup.Holder`). |

## Regras (aprendidas)

- A cópia só é trocada no início do `build` da tela (`source.sync`). **Nunca sincronize em `overlays`**: os textos do frame apontam para a cópia; trocar no meio do quadro desenha memória liberada (crash).
- `Context.chart()`/`Context.ledger()` devolvem `shown` (a cópia) só nas telas que passam por `Context.through()`: Plano de contas e, quando há `entries`, Extrato (com o diálogo Lançar e a gaveta). As demais continuam no `Book`. Ids da facade e do `Book` são diferentes: nunca misture.
- Escrita de lançamento das telas passa por `screens/entry_writes.zig`: pela cópia quando `Context.facade()`, senão no `Book`.
- Plano de contas com cópia sem `entries`: sem saldos (`—`) nem totais. Com `entries`, mostra saldos e totais da cópia.
- Ao mudar uma conta, `LedgerUseCase.change` mantém `closing_day`/`due_day` que o formulário não envia.

## Estado (Plano de contas, Extrato e Lançar pelo `public` do Java)

Feito, sobre o `public` do Java:
- Plano de contas: leitura e escrita (criar, editar, congelar, excluir) sobre `public.account` (`application/usecases/ledger_use_case.zig` → porta `ports/chart_repository.zig` → `infrastructure/persistence/postgres_chart_repository.zig`). Excluir recusa (`account.in_use`) se algo aponta para a conta ou subcontas (lançamentos, orçamento, regras, itens); mover lançamentos (`rebase`) não existe no modo banco.
- Extrato e Lançar: leitura (lançamentos com pernas, mês fechado) e escrita (lançar, editar, estornar, excluir) sobre `public.transaction`/`transaction_split` (`LedgerUseCase` → porta `ports/transaction_repository.zig` → `infrastructure/persistence/postgres_transaction_repository.zig`). Gravar um lançamento é uma transação do banco.

Observado em 21/12/2026: nenhuma raiz de composição passa `chart`/`entries` a `runWith`. O `standalone` e o `client` leem e gravam o livro escolhido pela porta `ports/ledger_store.zig` (`FinanceLedger` no banco próprio; `RemoteLedgerStore` no servidor), e o `server` chama os casos de uso direto, em protobuf (`infrastructure/http/server/`). Este caminho fica para os testes.

Pendências deste caminho, se voltar a ser montado:
1. Transação no plano: `remove` apaga as contas uma a uma, da mais funda para cima (um erro no meio deixa a árvore consistente, mas parcial).
2. Fechar/reabrir mês no modo banco (`ledger.dat_closed_until` só é lido) e projetos (itens): `cod_item` é lido e regravado, mas a cópia não tem os projetos.

## Testes

- `src/test/application/chart_facade_test.zig` (escritas e recusas), `memory_charts.zig` (repositório em memória com `fail`, `used`, contadores `saved`/`removed`), `src/test/infrastructure/ui/chart_mirror_test.zig` (a tela sobre a facade) e `src/test/infrastructure/persistence/chart_rows_test.zig` (mapeamento e SQL). A parte que precisa de servidor (`PostgresChartRepository`) é `// coverage: off`.
- Lançamentos: `src/test/application/entry_facade_test.zig`, `memory_transactions.zig` (guarda o que grava; `fail`, `fail_closed`, contadores; `unused()` para testes que não tocam lançamentos), `src/test/infrastructure/ui/statement_mirror_test.zig` (Extrato, Lançar e gaveta sobre a facade) e `src/test/infrastructure/persistence/transaction_rows_test.zig` (mapeamentos, texto de data/valor, SQL, montagem). `PostgresTransactionRepository` é `// coverage: off`.
- Execução real: exportar `DRACMA_DB_PASSWORD` e `dracma standalone` (config em `application.yaml`, banco `dracma` em localhost). Os dados são reais: não imprimir nomes nem valores nos logs.
