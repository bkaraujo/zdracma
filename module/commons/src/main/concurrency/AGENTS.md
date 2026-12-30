# commons::concurrency — threads, waits and pools

Lock-free where it can be (optimistic compare-and-swap), Zig `std` only, Linux (`epoll`, `eventfd`) for the reactor.
Priority of the owner: stability, then speed, then memory.

`commons/concurrency.zig` is the public API: whoever uses this imports it and writes `concurrency.ThreadPool`,
`concurrency.Reactor`, `concurrency.readable`... The files of this directory are private (`layer` of `build.conf`); only the
tests of `commons` reach them, for what only a test uses. Each structure has a directory: its types and constants are in
`types.zig`, and the other files have only functions; a type names the ones that are its methods. What depends on the `T`
of `Ring(T)` and `ObjectPool(T)`, as `init`, is written in the type.

| File | Role |
|---|---|
| `atomics.zig` | `swap` (the compare-and-swap of the loops; tests make it lose with `forced_failures`), `swapStrong` (a transition tried once); the only file allowed to compare-and-swap (`ban`), `lower`, `waitAtMost`, `nap` |
| `ring/` | `Ring(T)`: bounded MPMC queue (Vyukov), no lock, nothing allocated after `init` |
| `thread_pool/` | `ThreadPool`: fixed threads shared by every task; `submit` (never blocks: `Full`/`Closed`), `submitWait`, `run`; `stats()` (threads, busy, queued, capacity) |
| `reactor/epoll.zig` | the system calls of the `Reactor` over its epoll set |
| `reactor/` | `Reactor`: one thread on `epoll`; a `Wait` parked on a descriptor and/or a deadline leaves the pool's threads free |
| `fiber/` | `Fiber`: a body on its own stack that parks on the `Reactor` and resumes on any thread of the pool; `readable`, `writable` |
| `socket/` | `Socket`: non-blocking TCP socket with `std.Io` `Reader`/`Writer`; a read or write that would block waits with `readable`/`writable`, up to `timeout_ms` (with `patient` false it fails instead). `connect` turns on keepalive (30 s idle, 3 probes 10 s apart) and `TCP_USER_TIMEOUT` (60 s), so a peer that vanished is noticed in about a minute |
| `periodic/` | `Periodic`: a job every `interval_ms`, parked on the reactor between runs; with the reactor full it warns once and asks again until there is room (it holds a thread of the pool meanwhile) |
| `object_pool/index_stack.zig` | `IndexStack`: the lock-free stack (Treiber, with a tag) of the slots of an `ObjectPool` |
| `object_pool/` | `ObjectPool(T)` + `Factory(T)`: lends objects (connections, buffers); lock-free stacks of idle and free slots; `maintain` closes an expired object where it lies in the idle stack (its slot `held`, then `hollow`), so the others are lent all along; `release` closes what is not `sound` (`Factory`); a maker with no room (`Factory.crowded`) makes `acquire` wait for one lent; `stats()` (max, idle, lent, waiting, timeouts of acquire, stuck past the lease) |
| `gate/` | `Gate`: how many may do something costly at once (`enter`, `leave`), an `ObjectPool` of nothing: a fiber waits parked, up to a patience |
| `lock/` | `Lock`: for who has no `Io` to give a `std.Io.Mutex` (the logger): spins a little, then sleeps on a futex |
| `object_pool/settings.zig` | `PoolSettings` of an `ObjectPool`, from `application.yaml` and `DRACMA_POOL_*` |

```zig
var threads = try concurrency.ThreadPool.init(gpa, io, .{ .size = 10 });   // dracma.server.threads
try threads.start();
defer threads.deinit();                                        // waits for what was submitted, warns every report_ms
var reactor = try concurrency.Reactor.init(gpa, io, &threads, .{ .slots = 320 });
try reactor.start();
defer reactor.deinit();                                        // cancels every wait: their tasks run with .canceled

try reactor.park(&wait, fd, 30_000);   // wait.task runs once, on the pool, with wait.outcome = .ready | .timeout | .canceled
try reactor.parkOn(&wait, fd, .writable, 30_000);
_ = reactor.cancel(&wait);             // false when it already ended
const ticket = try reactor.reserve();  // a slot now, parked later: cancelTicket works before arm too
_ = reactor.cancelTicket(ticket);      // arm then runs the task at once, with .canceled
try reactor.arm(ticket, &wait, .{ .fd = fd, .interest = .readable, .timeout_ms = 30_000 });

try job.fiber.init(&reactor, .{ .body = Job.body, .finished = Job.finished }, .{ .stack_kb = 256 });
try job.fiber.start();                 // or job.fiber.run(): here, until it parks or ends
// in the body (or anything it calls): parks inside a fiber, `poll` outside one
const outcome = try concurrency.readable(fd, 30_000);   // .ready | .timeout | .canceled; error.Full | Closed | Unwatchable
// `finished` runs on the thread that ran the fiber once `body` returned: job.fiber.deinit() there or later

var pool = try concurrency.ObjectPool(T).init(gpa, io, "main", factory, settings);
defer pool.deinit();                   // debug "pool main closing (N idle, M lent)"; lent leases must be back
var upkeep = concurrency.Periodic.init(&reactor, io, settings.maintenance_interval_ms, .{ .context = &pool, .run = concurrency.ObjectPool(T).lookAfter });
try upkeep.start();
defer upkeep.stop();
const lease = try pool.acquire();      // error.Timeout | Closed | CreateFailed; in a fiber, waits parked (frees the thread)
defer pool.release(lease);             // or pool.discard(lease) when the object failed
```

## Rules

- No component makes its own thread: work goes to the shared `ThreadPool`; whatever waits for IO or time parks on the
  `Reactor`, so the pool keeps taking tasks.
- Never park or wait holding a lock. Every wait tolerates spurious wakes: read the value again and wait again.
- A task that parks itself again holds a reference (`holds` of `Periodic`, `live` of the HTTP server) until it stops
  touching `self`; `stop` waits for it to reach zero. Otherwise the wait fires, `stop` returns and the task uses freed memory.
- Thread stacks are at least `min_stack_kb` (1024): safe builds keep a 256 KiB signal stack in each thread's TLS, and glibc
  refuses a thread whose stack does not hold its TLS.
- A waker that may come before the waiter parks (`ObjectPool` and its fibers) uses `fiber.hold`/`reserve` and
  `cancelTicket`: the ticket is known before the park, so the wake is not lost. Stale tickets are only skipped.
- A fiber's body may resume on another thread after each wait: it keeps nothing `threadlocal` across one, and holds no
  lock while it waits. A fiber is not moved after `init`; its stack (256 KiB by default, guard page below) is mapped
  lazily, so only the pages it touches take memory.
- A descriptor goes in the epoll set before its slot is armed (`Reactor.arm`): after that the wait may have ended and the
  same descriptor be parked by someone else, whose registration a late one would replace. An event that comes in between
  leaves the slot `early`.
- One submission wakes one thread of the `ThreadPool`; a thread that takes a task and sees another ready wakes the next
  (`passOn`), because the ring holds back what is behind a push still going on.
- Order of shutdown: users of the reactor (`Server.stop`, `Periodic.stop`), the pools, then the reactor, then the threads.

## `ObjectPool` settings (`object_pool/settings.zig`)

| Field | Default | Variable (`DRACMA_POOL_<FIELD>`, or `DRACMA_POOL_<NAME>_<FIELD>` for pool `<NAME>`, which wins) |
|---|---|---|
| `min_idle` | 0 | `MIN_IDLE` — kept open by `maintain()`, even past `idle_timeout_ms` |
| `max_size` | 10 | `MAX_SIZE` |
| `acquire_timeout_ms` | 30000 | `ACQUIRE_TIMEOUT_MS` |
| `idle_timeout_ms` | 600000 | `IDLE_TIMEOUT_MS` (0 = off) — idle beyond `min_idle`, oldest first |
| `max_lifetime_ms` | 1800000 | `MAX_LIFETIME_MS` (0 = off) |
| `validate_on_acquire` | true | `VALIDATE_ON_ACQUIRE` (`true/false/1/0/yes/no/on/off`) |
| `lease_timeout_ms` | 60000 | `LEASE_TIMEOUT_MS` (0 = off) — lent longer than this: warning, once |
| `maintenance_interval_ms` | 1000 | `MAINTENANCE_INTERVAL_MS` — period of the `Periodic` that runs `lookAfter` |

Order: defaults → env (`fromEnvironment`), or any base → env (`overridden`; the server's base is
`dracma.server.persistence.pool` of `application.yaml`). Invalid value: warning, ignored. `init` normalizes
(`max_size ≥ 1`, `min_idle ≤ max_size`). Factory callbacks run with no lock held. Idle is LIFO: hot objects are reused,
cold ones expire.
