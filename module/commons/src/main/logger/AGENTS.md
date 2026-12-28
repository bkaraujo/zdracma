# commons::logger — logging in plain Zig

Facade in `logger.zig` (one level up); implementation here. `Core` (`core.zig`) is one shared instance per process: a
`Lock` (spins a little, then a futex; no libc, no `Io` to give) for the filter and the list of channels, another for the
lines on their way to the channels, so a slow disk holds only who is writing a line, and the filter and the channels. No GLib, and libc is optional (`zig build cross` builds
without it): with libc, local time comes from `localtime_r` (hand-declared, with its `Tm` layout checked by a test) and
`init` reads `std.c.environ`; without it the line carries UTC and the environment comes from
`logger.useEnvironment(init.environ_map)`.

## Use

```zig
const logger = @import("logger.zig");

const module_name: []const u8 = "concurrency"; // top of the file: the directory from `src/main`, dotted

logger.init(init.gpa); // only in the `main` of `dracma`, before the threads that log
defer logger.deinit();

logger.info(module_name, "pool initializing", .{});
try logger.setScopeLevel("dracma", .debug);
if (logger.enabled(.trace, module_name)) { ...expensive argument... }
```

- Functions: `verbose trace debug info warn error fatal` (`logger.@"error"`), all `(scope, format, args)`.
- Arguments are formatted only when the message passes the level. Messages over 2048 bytes are cut.
- Scope is explicit (no stack walking): always the file's `module_name`, never a literal. The scope, the levels, the
  messages and what never goes in a log follow the "Logging" section of the root `AGENTS.md` (the owner's standard for
  all the code): in `commons`, the directory with no prefix (`concurrency`, `protocol.http`); in `dracma`, `dracma.` plus
  the directory (`dracma.infrastructure.persistence`).

## Memory and lifetime

The singleton is built without memory; `main` gives it the application's GPA with `logger.init(gpa)` (only the `main` of
`dracma`, for every mode). The GPA holds the scope levels and their cache, both freed by `logger.deinit()`; the logger takes no
memory from libc.

- `init` keeps the global level in force, drops scope levels of an earlier `init` and reads the environment.
- Before `init` and after `deinit`: console channel (`setChannel`/`addChannel` work), global level (`info`, `setLevel`
  works), environment not read, and `setScopeLevel` returns `error.OutOfMemory`.
- `deinit` returns to that state, console channel included; it frees no channel (their owners do).
- All of it is under the lock, but `init`/`deinit` belong at the start and end of `main`: a message logged outside them
  only gets the defaults.

## Levels

`LogLevel` (`types.zig`): `off < verbose < trace < debug < info < warn < error < fatal`. A message passes when its level
is at or above the threshold; `off` silences everything. Default global level: `info`.

`LogFilter` (`filter.zig`): global level plus a level per scope. A scope inherits the closest configured prefix
(`commons.uuid.v4` → `commons.uuid` → `commons` → global). Answers are cached by scope; any change drops the cache.
Not thread-safe by itself: `Core` locks.

## Channels

`Channel` (`channel.zig`) is a vtable: `{ context, write_fn }`, one finished line per `write`. Any type can make one.
Add it with `logger.addChannel` (up to `core.max_channels`, else `error.TooManyChannels`), replace all with
`logger.setChannel`, drop it with `logger.removeChannel`. The logger does **not** own a channel: the owner keeps it
alive until it is removed (tests call `logger.deinit()`, which restores the console, before freeing a `MemoryChannel`).

- `console_channel.console` (`console_channel.zig`): stderr. The default channel. In a test binary (`builtin.is_test`) it writes nothing, so `zig build test` prints no log (the owner's request, 28/12/2026); a test that needs the lines uses a `MemoryChannel`.
- `FileChannel` (`file_channel.zig`): writes to a file, colors removed (`plain`), emptied on open and, on Linux, open to append (two programs in one directory do not write over each other); `dracma` replaces the console by a file of the working directory, `dracma-standalone.log` or `dracma-<server|client>-YYYYmmdd-HHMMSS.log` with the start of the process in local time (`DRACMA_LOG_FILE` names another), and keeps the console if the file cannot be created or `DRACMA_LOG_FILE` is `-` (the Docker images). Close it after `removeChannel`.
- `MemoryChannel` (`memory_channel.zig`): keeps lines (`count`, `line`, `clear`, `deinit`); for tests and log screens. Must not move while the logger holds `channel()`.
- `RecentChannel` (`recent_channel.zig`): keeps the last 50 WARN, ERROR and FATAL lines (time, level, scope, message cut on a UTF-8 boundary) in a ring under the lock; `recent(into)` copies them out, newest first. The server and the standalone mode add it for the screen Administração.

Line: `YYYY-MM-DD HH:MM:SS <colored LEVEL> scope - message`. Color is part of the line (ANSI).
A channel must not log from `write`: the logger holds the lock of the delivery.

## Environment

Read by `init`. See `config.zig`.

- `DRACMA_LOG_LEVEL=debug`: global level.
- `DRACMA_LOG_LEVEL_COMMONS_UUID=trace`: level of scope `commons.uuid` (`_` → `.`, lowercase).
- Level names are case-insensitive; `warning` = `warn`. An invalid value logs a warning and is ignored.

## Files

| File | Role |
|---|---|
| `core.zig` | `Core`: mutex, filter, channels; `shared()` singleton; `render`, `emit`, `formatMoment` |
| `filter.zig` | `LogFilter` |
| `config.zig` | environment parsing (`parseLevel`, `scopeOf`, `entry`) |
| `channel.zig`, `console_channel.zig`, `file_channel.zig`, `memory_channel.zig`, `recent_channel.zig` | channels |
| `types.zig` | `LogLevel` |

## Not done (Java `Logger` has it)

Stack trace in `fatal`, caller override (`withCaller`), JUL/SLF4J bridges, MDC, thread name in the line.
