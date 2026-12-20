# commons::persistence

| Dir | Role |
|---|---|
| `driver/postgresql.zig` | Minimal PostgreSQL client (protocol 3.0, SCRAM-SHA-256). One `Connection` per thread or fiber at a time. On Linux the socket is non-blocking (`concurrency/socket.zig`): waiting for the server parks the fiber that queries on the `Reactor` and frees its thread, and `poll`s outside a fiber; elsewhere it is a `std.Io` stream. An IP address connects without blocking; a host name is looked up through `std.Io`, which blocks. A server that cannot be reached fails `open` with `Unreachable`. `query`/`exec` use the extended query (one statement, text params); `script` the simple query (many statements, no params: migrations). `lastCode` is the SQLSTATE of the last error; a user or password the server does not take (`28P01`, `28000`) fails `open` with `AuthenticationFailed`. |
| `pooling/` | `pg_driver.zig`: the connection pool, an `ObjectPool(pg.Connection)` of `concurrency/`, configurable by `DRACMA_POOL_*`. See `pooling/AGENTS.md`. |
| `repository/` | Generic repository of one table (the Java `JDBCRepository`). See below. |

Pool over PostgreSQL: `pooling/pg_driver.zig` gives the `Factory` that opens, closes and validates a `pg.Connection`.

## repository/

- `sql.zig`: `Table{schema, name, columns, primary_keys, immutable}` and `Sql(table)`, the statements built at compile time (`select_all`, `select_by_key`, `exists_by_key`, `count`, `insert`, `update`, `upsert` = `on conflict (pk) do update`/`do nothing`, `delete`, `selectWhere(tail)`). `$n` placeholders; nothing else spells a table or a column. An update writes the columns that are neither of the key nor `immutable`.
- `executor.zig`: driven port `Executor` (`query`, `exec`) and `Cursor` (`next`, `finish`), params and cells as text. `pg_executor.zig` is its adapter over a `pg.Connection`.
- `repository.zig`: `Repository(T, Mapping)` with `findAll`, `findWhere`, `findById`, `exists`, `count`, `insert`, `update`, `save`, `deleteById`. The `Mapping` (pub decls) gives `table`, `map(arena, cells) !T` and, to write, `values(arena, entity) ![columns]Param`; without `values` a write is a compile error.
- A repository opens no transaction; SQL beyond the CRUD is built from the constants of the table (`dracma/infrastructure/persistence/account_table.zig`).
- Layers: `dracma/application` and `dracma/domain` cannot import `commons/persistence`; only `infrastructure/` uses this.
