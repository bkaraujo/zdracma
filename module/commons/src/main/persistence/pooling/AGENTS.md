# commons::persistence::pooling — connection pool

`Pool` (`pool.zig`): lends connections to threads, in plain Zig over `std.Io` (`Io.Mutex` + `Io.Condition` block `acquire`
while all are lent; idle connections are a LIFO `ArrayList`). Driver-agnostic: a `Driver` (`context`, `open`, `close`,
`valid`, plain functions) says what a connection is. `pg_driver.zig` is the PostgreSQL one (`valid` = idle and answers `SELECT 1`).

```zig
var source = pg_driver.Source{ .gpa = gpa, .io = io, .options = .{ .database = "d", .user = "u", .password = "p" } };
var pool = Pool.init(gpa, io, pg_driver.driver(&source), Settings.fromEnvironment("main"));
defer pool.deinit();                         // closes idle; lent leases must be back
const lease = try pool.acquire();            // error.Timeout | Closed | OpenFailed | OutOfMemory
defer pool.release(lease);                   // or pool.discard(lease) when the connection failed
const conn = pg_driver.connection(lease);
```

A `Pool` must not move once shared.

## Settings (`settings.zig`)

| Field | Default | Variable (`DRACMA_POOL_<FIELD>`, or `DRACMA_POOL_<NAME>_<FIELD>` for pool `<NAME>`, which wins) |
|---|---|---|
| `min_idle` | 0 | `MIN_IDLE` — kept open by `maintain()` |
| `max_size` | 10 | `MAX_SIZE` |
| `acquire_timeout_ms` | 30000 | `ACQUIRE_TIMEOUT_MS` |
| `idle_timeout_ms` | 600000 | `IDLE_TIMEOUT_MS` (0 = off) |
| `max_lifetime_ms` | 1800000 | `MAX_LIFETIME_MS` (0 = off) |
| `validate_on_acquire` | true | `VALIDATE_ON_ACQUIRE` (`true/false/1/0/yes/no/on/off`) |

| `lease_timeout_ms` | 60000 | `LEASE_TIMEOUT_MS` (0 = off) — lent longer than this: warning |
| `maintenance_interval_ms` | 1000 | `MAINTENANCE_INTERVAL_MS` — period of the `Keeper` |

Order: defaults → env (`fromEnvironment`), or any base → env (`overridden`; the server's base is `dracma.server.persistence.pool` of
`application.yaml`). Invalid value: warning, ignored. `Pool.init` normalizes (`max_size ≥ 1`, `min_idle ≤ max_size`).

## Notes

- `Keeper` (`keeper.zig`) is the pool's dedicated thread: `maintain()` (drops expired idle, refills `min_idle`) and
  `checkLeases()` (warns once per connection lent too long; never closes it under its borrower). `Keeper.init(&pool, io)`,
  `start()`, `stop()` before `pool.deinit()`.
- Driver callbacks run without the pool lock; `close()` closes idle now and lent ones when they come back (`deinit` calls it).
- Idle is LIFO: hot connections are reused, cold ones expire.
- `pg_driver.open`/`valid` are `// coverage: off`: they need a live server.
