# commons::persistence

`persistence.zig` (ao lado desta pasta) é a API pública: a porta `Connection`, `Repository`, `Executor` e companhia, e um
namespace por provedor de banco. O que está nesta pasta é privado (regra `layer` do `build.conf`). Em cada pasta os tipos
ficam em `types.zig` e os outros arquivos têm só funções; `driver/` e `repository/` não conhecem os provedores.

`Connection` é a porta de uma sessão com um banco (`query`, `exec`, `script`, `setTimeouts`, `ping`, `close`, `lastCode`, e o
estado que serve a qualquer um: `broken`, `transaction`, `timeouts`). O adaptador de um provedor a tem como campo, preenche a
`Connection.VTable` e se acha a partir dela (`PgConnection.of`), então ela só anda por ponteiro. Quem consulta recebe
`*persistence.Connection`; só quem abre conhece o provedor:

```zig
const persistence = @import("commons/persistence.zig");
const conn = try persistence.postgresql.PgConnection.open(gpa, io, options); // *persistence.Connection
defer conn.close();
```

| Dir | Papel |
|---|---|
| `provider/postgresql.zig` | A interface do provedor PostgreSQL, o `postgresql` de `persistence.zig`. |
| `provider/postgresql/` | `driver.zig` (o adaptador `PgConnection`), `authentication.zig`, `messages.zig` (o protocolo), `rows.zig`, `native.zig` e `portable.zig` (os transportes), `pool.zig` e `executor.zig`. Cliente PostgreSQL mínimo (protocolo 3.0, SCRAM-SHA-256). Uma `Connection` por thread ou fibra de cada vez. No Linux o socket não bloqueia (`Socket` de `concurrency.zig`): esperar o servidor estaciona no `Reactor` a fibra que consulta e libera a thread dela, e faz `poll` fora de uma fibra; nos outros sistemas é um stream de `std.Io`. Um endereço IP conecta sem bloquear; um nome de host é procurado pelo `std.Io`, que bloqueia a thread (com o prazo do `resolv.conf`), e os endereços dele são tentados um a um. Ver "Prazos" abaixo. Servidor inalcançável falha o `open` com `Unreachable`. `query`/`exec` usam a consulta estendida (um comando, parâmetros em texto); `script`, a simples (vários comandos, sem parâmetros: migrações). `lastCode` é o SQLSTATE do último erro; usuário ou senha que o servidor não aceita (`28P01`, `28000`) falha o `open` com `AuthenticationFailed`; servidor sem vaga (`53300`), com `TooManyConnections`. Senha em claro só vai para esta máquina (loopback): não há TLS. O log de tempo (`query in N us`) sai em `trace`, como o SQL, e não o repete: ele já saiu na linha dele. A sessão pede `DateStyle=ISO`. |
| `driver/` | A porta `Connection` (`connection.zig`), `Rows` e `Row` (`rows.zig`), `Param` e `Timeouts`, o que os provedores compartilham. Em `statement_log.zig`, o log de cada comando enviado (escopo `persistence.driver`): em `trace`, uma linha com o SQL; em `verbose`, mais uma só com os parâmetros, se houver (`$1='a', $2=null`), cada um cortado em 128 bytes. Senha nunca sai: SQL com `password '` para na primeira aspa, e comando que cita `password` ou `_hash` mostra `***` no lugar de todos os parâmetros. Coluna nova com segredo tem de cair nessa regra. Cada linha é cortada em 2048 bytes. |
| `repository/` | Repositório genérico de uma tabela (o `JDBCRepository` do Java). Ver abaixo. |

## Prazos (`persistence.Timeouts`, em ms; 0 = sem limite)

| Campo | Padrão | O que limita |
|---|---|---|
| `connect_ms` | 5000 | conectar (por endereço), cada resposta até a sessão abrir, e o `ping` |
| `statement_ms` | 30000 | o `statement_timeout` da sessão: o servidor cancela o comando (SQLSTATE `57014`), espera por trava incluída, e a conexão segue |
| `response_ms` | 40000 | o silêncio do servidor enquanto deve uma resposta; passou, a conexão está perdida (`ConnectionLost`) |
| `idle_transaction_ms` | 60000 | o `idle_in_transaction_session_timeout` da sessão: transação aberta e parada é encerrada pelo servidor, que solta as travas dela |

- `response_ms` fica acima de `statement_ms`: um servidor vivo responde o cancelamento antes de a conexão ser dada por perdida.
- Conexão `broken` falha toda chamada seguinte na hora: o `rollback` depois de um prazo estourado não espera outro prazo.
- `setTimeouts` troca os prazos de uma conexão aberta; `Timeouts.unlimited()` é para o que demora o que demorar (migração).
- O sistema vigia o socket (`Socket` de `concurrency.zig`, keepalive e `TCP_USER_TIMEOUT`): servidor que sumiu sem fechar a conexão é notado em cerca de 1 min, mesmo com ela ociosa ou sem prazo.
- O servidor vigia do mesmo jeito (`tcp_keepalives_*` e `tcp_user_timeout` da sessão, na abertura): cliente que sumiu perde a sessão, e a trava do banco, em cerca de 1 min, e não nas 2 h do sistema.
- SCRAM começado tem de ir até a prova do servidor (`Proof`): `AuthenticationOk` ou pedido de senha em claro no meio é `AuthenticationFailed`.
- `Rows.end` descarta o resto e responde o erro que vier nele (restrição conferida no fim do comando): use-o depois de ler o que interessa de um comando que grava. `Rows.finish` engole esse erro: serve ao `defer`.
- O servidor não escolhe quanto trabalho a prova custa: mais de `scram.max_rounds` (1 milhão) rodadas são recusadas.
- Fora do Linux (`Portable`), o stream de `std.Io` ainda não tem prazo: vale só o `statement_timeout` do servidor.

## Pool de conexões (`pg.Pool`)

`provider/postgresql/pool.zig`: `pg.Pool` é um `ObjectPool(persistence.Connection)` (ver `concurrency/AGENTS.md`), configurável por
`DRACMA_POOL_*`, e a `Factory` que abre, fecha e valida
conexões (`valid` = ociosa e responde o `ping`, um `select 1` que espera no máximo o prazo de conexão, `connect_ms`).

`sound`, conferido a cada `release` sem falar com o servidor: conexão quebrada ou ainda em transação é fechada, nunca
devolvida, mesmo com `validate_on_acquire` desligado. Banco fora: um `warn` com o erro na primeira conexão que não abre e um
`info` quando volta a abrir (`PoolSource.failing`), não um por tentativa.

Servidor sem vaga para mais uma conexão (SQLSTATE `53300`: do servidor, do banco ou do papel): `PoolSource.crowded` diz isso ao
pool, e quem pediu espera uma das conexões do próprio pool voltar (tentando abrir de novo a cada 250 ms), até
`acquire_timeout_ms`, em vez de falhar. Sem nenhuma aberta no pool, falha na hora.

```zig
var source = pg.PoolSource{ .gpa = gpa, .io = io, .options = .{ .database = "d", .user = "u", .password = "p" } };
var pool = try pg.Pool.init(gpa, io, "main", pg.poolFactory(&source), concurrency.PoolSettings.fromEnvironment("main"));
defer pool.deinit();
const lease = try pool.acquire();
defer pool.release(lease);
const conn = lease.object;
```

Nenhuma conexão espera o servidor para sempre ("Prazos", acima): um banco que some sem fechar a conexão não prende
as do pool, e o desligamento, que espera as emprestadas voltarem, termina.

`create` e `valid` de `pool.zig` são `// coverage: off`: precisam de um servidor vivo. O servidor cuida do pool com um
`Periodic` no seu reator (`module/dracma/src/main/infrastructure/http/server/run.zig`); o modo `standalone` não usa pool
(observado: a sessão é a conexão do próprio usuário).

### Teste de stress (regra do dono)

"O uso do pool de conexão com teste de stress é de absoluta importância." Toda mudança no pool (aqui ou em
`concurrency/object_pool/`) roda o teste de stress do pool em `module/dracma/src/test/database.zig` (muitos usuários,
poucas conexões, nenhum vendo o que é de outro, nenhuma conexão esquecida emprestada; `zig build test-database`, job
`database` do CI) além dos de `commons` (`pool_pg_test.zig`, `concurrency_object_pool_test.zig`, que também tem uma corrida
de stress). Prioridade: estabilidade, depois desempenho, por fim memória; atômicos otimistas no lugar de locks.

## repository/

- `types.zig` e `sql.zig`: `Table{schema, name, columns, primary_keys, immutable}` e `Sql(table)`, os comandos montados em compile time (`select_all`, `select_by_key`, `exists_by_key`, `count`, `insert`, `update`, `upsert` = `on conflict (pk) do update`/`do nothing`, `delete`, `selectWhere(tail)`). Marcadores `$n`; nada mais escreve nome de tabela ou coluna. Um update grava as colunas que não são da chave nem `immutable`.
- `executor.zig`: porta `Executor` (`query`, `exec`) e `Cursor` (`next`, `finish`), parâmetros e células em texto. O adaptador dela sobre uma `Connection` é o `pg.PgExecutor` (`provider/postgresql/executor.zig`).
- `repository.zig`: `Repository(T, Mapping)` com `findAll`, `findWhere`, `findById`, `exists`, `count`, `insert`, `update`, `save`, `deleteById`. O `Mapping` (declarações `pub`) dá `table`, `map(arena, cells) !T` e, para gravar, `values(arena, entity) ![columns]Param`; sem `values`, gravar é erro de compilação.
- Um repositório não abre transação; SQL além do CRUD é montado com as constantes da tabela. Observado em 28/12/2026: o `dracma` não usa `Repository`, só `Executor`; ficam os testes do `commons`.
- Camadas: `dracma/application` e `dracma/domain` não importam `commons/persistence.zig`; só a `infrastructure/` o usa.
