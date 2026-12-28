# commons::persistence

| Dir | Papel |
|---|---|
| `driver/postgresql.zig` | Cliente PostgreSQL mínimo (protocolo 3.0, SCRAM-SHA-256). Uma `Connection` por thread ou fibra de cada vez. No Linux o socket não bloqueia (`concurrency/socket.zig`): esperar o servidor estaciona no `Reactor` a fibra que consulta e libera a thread dela, e faz `poll` fora de uma fibra; nos outros sistemas é um stream de `std.Io`. Um endereço IP conecta sem bloquear; um nome de host é procurado pelo `std.Io`, que bloqueia a thread (com o prazo do `resolv.conf`), e os endereços dele são tentados um a um. Ver "Prazos" abaixo. Servidor inalcançável falha o `open` com `Unreachable`. `query`/`exec` usam a consulta estendida (um comando, parâmetros em texto); `script`, a simples (vários comandos, sem parâmetros: migrações). `lastCode` é o SQLSTATE do último erro; usuário ou senha que o servidor não aceita (`28P01`, `28000`) falha o `open` com `AuthenticationFailed`; servidor sem vaga (`53300`), com `TooManyConnections`. Senha em claro só vai para esta máquina (loopback): não há TLS. O log de tempo mostra o começo do SQL até a primeira aspa (`labelOf`): depois dela pode vir o CPF de um papel ou uma senha. A sessão pede `DateStyle=ISO`. |
| `driver/statement_log.zig` | O log de cada comando enviado (escopo `persistence.driver`), uma linha: em `trace`, o SQL; em `verbose`, o SQL com os parâmetros (`params: [$1='a', $2=null]`), cada um cortado em 128 bytes. Senha nunca sai: SQL com `password '` para na primeira aspa, e comando que cita `password` ou `_hash` mostra `***` no lugar de todos os parâmetros. Coluna nova com segredo tem de cair nessa regra. A linha inteira é cortada em 2048 bytes. |
| `pooling/` | `pg_driver.zig`: o pool de conexões, um `ObjectPool(pg.Connection)` de `concurrency/`, configurável por `DRACMA_POOL_*`. Ver `pooling/AGENTS.md` (inclui o teste de stress obrigatório). |
| `repository/` | Repositório genérico de uma tabela (o `JDBCRepository` do Java). Ver abaixo. |

## Prazos (`pg.Timeouts`, em ms; 0 = sem limite)

| Campo | Padrão | O que limita |
|---|---|---|
| `connect_ms` | 5000 | conectar (por endereço), cada resposta até a sessão abrir, e o `ping` |
| `statement_ms` | 30000 | o `statement_timeout` da sessão: o servidor cancela o comando (SQLSTATE `57014`), espera por trava incluída, e a conexão segue |
| `response_ms` | 40000 | o silêncio do servidor enquanto deve uma resposta; passou, a conexão está perdida (`ConnectionLost`) |
| `idle_transaction_ms` | 60000 | o `idle_in_transaction_session_timeout` da sessão: transação aberta e parada é encerrada pelo servidor, que solta as travas dela |

- `response_ms` fica acima de `statement_ms`: um servidor vivo responde o cancelamento antes de a conexão ser dada por perdida.
- Conexão `broken` falha toda chamada seguinte na hora: o `rollback` depois de um prazo estourado não espera outro prazo.
- `setTimeouts` troca os prazos de uma conexão aberta; `Timeouts.unlimited()` é para o que demora o que demorar (migração).
- O sistema vigia o socket (`concurrency/socket.zig`, keepalive e `TCP_USER_TIMEOUT`): servidor que sumiu sem fechar a conexão é notado em cerca de 1 min, mesmo com ela ociosa ou sem prazo.
- O servidor vigia do mesmo jeito (`tcp_keepalives_*` e `tcp_user_timeout` da sessão, na abertura): cliente que sumiu perde a sessão, e a trava do banco, em cerca de 1 min, e não nas 2 h do sistema.
- SCRAM começado tem de ir até a prova do servidor (`Proof`): `AuthenticationOk` ou pedido de senha em claro no meio é `AuthenticationFailed`.
- `Rows.end` descarta o resto e responde o erro que vier nele (restrição conferida no fim do comando): use-o depois de ler o que interessa de um comando que grava. `Rows.finish` engole esse erro: serve ao `defer`.
- O servidor não escolhe quanto trabalho a prova custa: mais de `scram.max_rounds` (1 milhão) rodadas são recusadas.
- Fora do Linux (`Portable`), o stream de `std.Io` ainda não tem prazo: vale só o `statement_timeout` do servidor.

Pool sobre o PostgreSQL: `pooling/pg_driver.zig` dá a `Factory` que abre, fecha e valida uma `pg.Connection`.

## repository/

- `sql.zig`: `Table{schema, name, columns, primary_keys, immutable}` e `Sql(table)`, os comandos montados em compile time (`select_all`, `select_by_key`, `exists_by_key`, `count`, `insert`, `update`, `upsert` = `on conflict (pk) do update`/`do nothing`, `delete`, `selectWhere(tail)`). Marcadores `$n`; nada mais escreve nome de tabela ou coluna. Um update grava as colunas que não são da chave nem `immutable`.
- `executor.zig`: porta `Executor` (`query`, `exec`) e `Cursor` (`next`, `finish`), parâmetros e células em texto. `pg_executor.zig` é o adaptador dela sobre uma `pg.Connection`.
- `repository.zig`: `Repository(T, Mapping)` com `findAll`, `findWhere`, `findById`, `exists`, `count`, `insert`, `update`, `save`, `deleteById`. O `Mapping` (declarações `pub`) dá `table`, `map(arena, cells) !T` e, para gravar, `values(arena, entity) ![columns]Param`; sem `values`, gravar é erro de compilação.
- Um repositório não abre transação; SQL além do CRUD é montado com as constantes da tabela. Observado em 28/12/2026: o `dracma` não usa `Repository`, só `Executor`; ficam os testes do `commons`.
- Camadas: `dracma/application` e `dracma/domain` não importam `commons/persistence`; só a `infrastructure/` o usa.
