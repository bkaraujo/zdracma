# commons::persistence::pooling — PostgreSQL connection pool

`pg_driver.zig`: `Pool = ObjectPool(pg.Connection)` (see `concurrency/AGENTS.md`) and the `Factory` that opens, closes
and validates connections (`valid` = idle and answers `SELECT 1`).

```zig
var source = pg_driver.Source{ .gpa = gpa, .io = io, .options = .{ .database = "d", .user = "u", .password = "p" } };
var pool = try pg_driver.Pool.init(gpa, io, "main", pg_driver.factory(&source), Settings.fromEnvironment("main"));
defer pool.deinit();
const lease = try pool.acquire();
defer pool.release(lease);
const conn = lease.object;
```

`pg_driver.create`/`valid` are `// coverage: off`: they need a live server. The server looks after the pool with a
`Periodic` on its reactor (`module/dracma/src/main/infrastructure/http/server/run.zig`); the `standalone` mode does not.
