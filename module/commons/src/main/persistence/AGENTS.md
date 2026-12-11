# commons::persistence

| Dir | Role |
|---|---|
| `driver/pg.zig` | Minimal PostgreSQL client (protocol 3.0, SCRAM-SHA-256). One `Connection` per thread. |
| `pooling/` | Connection pool (`Pool`, plain Zig over `std.Io`), driver-agnostic, configurable by `DRACMA_POOL_*`. See `pooling/AGENTS.md`. |
| `repository/` | Empty. |

Pool over PostgreSQL: `pooling/pg_driver.zig` adapts `pg.Connection` to the pool `Driver`.
