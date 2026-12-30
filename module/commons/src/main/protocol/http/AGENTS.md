# commons::protocol::http — HTTP/1.1 layer (the server of HTTP/2 and the client)

Message model, parser, writer and a server over `std.Io.net`, Zig `std` only. The server also speaks HTTP/2 to a
client that opens with its preface (prior knowledge): see `../http2/AGENTS.md`. No routes, JSON or error format (those go
in the layers above, which depend on this one — never the other way).

Reference: https://developer.mozilla.org/en-US/docs/Web/HTTP

The public API is `../http.zig`. Three more files are public, each the interface of its part: `client.zig`,
`message.zig` and `server.zig`, whose names `http.zig` gives again. Everything else is private, and the build refuses it to `dracma` and to `commons/web`
(`layer` in `build.conf`). Types are in the `types.zig` of each directory; the other files hold only functions, and a type
names the ones that are its methods (`pub const start = servers.start;`).

| File | Role |
|---|---|
| `client.zig`, `message.zig`, `server.zig` | public interface of each part; `message.zig` has `splitTarget` too |
| `message/types.zig` | types of the messages, shared by the two sides (`Status` to `Response`) |
| `client/types.zig` | types of the client (`Call`, `Reply`, `Client`, `ClientConfig`...) |
| `server/types.zig` | types of the server and of its meter, and their constants (`Server`, `Filter`, `Meter`, `fiber_stack_kb`...) |
| `message/status.zig` | `Status` (non-exhaustive enum): `code()`, `reason()`, `hasBody()`, `custom(n)` (null outside 100–599) |
| `message/method.zig` | `Method`: `get head post put patch delete options`; `parse` (upper case only) |
| `message/media_type.zig` | `MediaType`: `value()`, `contentType()` (charset on text), `fromContentType` |
| `message/headers.zig` | `Headers`: lower-case names, `add`/`set`/`get`; CR, LF, NUL and non-token names → `error.InvalidHeader` |
| `message/cookie.zig` | `Cookie`: `session`, `expired`, `render`; `find` reads a request `Cookie` header |
| `message/request.zig` | methods of `Request`: `header`, `parameter`, `cookie`, `mediaType` |
| `message/response.zig` | methods of `Response` (`init`, `noContent`, `stream`, `header`, `mediaType`, `cookie`) and `Chunked.write` |
| `message/target.zig` | `splitTarget`, `parseQuery`, `decode`: path and query of a target, decoded |
| `message/digits.zig` | `number`: digits only, no sign nor `_` (lengths, chunks, escapes) |
| `wire/types.zig` | `Limits` and `ParseError`, which `http.zig` gives again |
| `wire/lines.zig` | reading of HTTP/1.1 common to the two sides: `readLine`, `readFields`, `readBody` (fixed or chunked). Recusa (400) LF solto, CR antes do fim de uma linha e, na extensão de um chunk, aspas abertas ou caracteres de controle fora o tab (smuggling atrás de um proxy) |
| `server/parser.zig` | `readRequest(arena, reader, Limits)`; `statusOf(err)` |
| `server/pace.zig` | `Pace`: how long the bytes of one request may take as a whole (a grace, plus 1 ms for every 8 bytes that came), for `server/socket.zig` and the streams of HTTP/2 |
| `server/writer.zig` | `writeResponse(w, response, keep_alive, head_only)` |
| `server/meter.zig` | `Meter`: requests by minute in 6 slots of atomic counters (5 minutes shown), by status class and by latency range (bounds 0.5 ms to 10 s); `filter()` measures the rest of the chain, an error counted as 500; `report(now_ms)` gives the minutes, the whole and p50/p95/p99 as range bounds |
| `server/server.zig` | methods of `Server`, and `Next.run`; detects HTTP/2 by the first bytes; answers in the `Fiber` of each connection |
| `server/socket.zig` | `Socket`: reader and writer of a socket, each read and write bounded by a timeout (`Socket` of `concurrency.zig`: parked in a fiber, `poll` outside) |
| `client/call.zig` | `Call` (method, path, fields, body) and `Reply` (status, fields, body) of the client |
| `client/http1.zig` | client side of HTTP/1.1 on one connection: `writeCall`, `readReply`, `exchange` |
| `client/socket.zig` | `Socket`: a stream of `std.Io.net` with a timeout on each read and write, through `std.Io` (Linux, Windows, Android) |
| `client/client.zig` | methods of `Client`: one server, HTTP/2 by prior knowledge with fallback to HTTP/1.1, one connection kept between calls |

## 1. Server

```zig
fn app(_: ?*anyopaque, arena: Allocator, req: *Request) anyerror!Response {
    var res = Response.init(.ok, "hi");
    try res.mediaType(arena, .text_plain);
    return res;
}
fn log(_: ?*anyopaque, arena: Allocator, req: *Request, next: Next) anyerror!Response {
    return next.run(arena, req);          // a filter decides whether to call next
}

var server = Server.init(gpa, io, .{ .handler = .{ .call = app }, .filters = &.{.{ .call = log }},
                                     .limits = .{ .body_of = largeOf } }); // larger bodies on some routes
try server.start(8080, &reactor);          // ServerConfig.address (127.0.0.1); 0 = free port; see concurrency/AGENTS.md
// Handlers and filters run in the fiber of the connection (512 KiB of stack): a wait for the client or for the
// database (pool and driver) parks it and frees the thread; they keep nothing threadlocal across such a wait.
server.port();
server.stop();                             // closes the waiting connections, waits for the ones being served
```

`ServerConfig.address` ("127.0.0.1"; o IP literal ouvido, IPv4 ou IPv6: `0.0.0.0` ou `::` são todas as interfaces; um nome não é IP e `start` o recusa), `ServerConfig.max_connections` (256; beyond it new clients wait in the kernel's backlog), `max_streams` (100; streams of one
HTTP/2 connection at once), `max_stream_memory` (256 MiB; what the HTTP/2 streams of all connections hold together), `keep_alive_timeout_ms` (30000; 0 =
off), `request_timeout_ms` (30000; bounds each read and write of a request in progress; 0 = off), `arrival_timeout_ms` (60000;
bounds the arrival of the request as a whole, `pace.zig`; 0 = off), `report_ms` (5000;
`stop` warns this often while connections are still served). The server reads them from `dracma.server.http` in
`application.yaml`; its threads are `dracma.server.threads`.

Filters run in list order. A handler or filter error → `ServerConfig.on_failure(err)` (default: 500 without body; never leak the error).

## 2. Request

`req.method`, `req.path` (decoded, no trailing slash, root = `/`), `req.parameter("q")` (decoded, repeated = last),
`req.header("Content-Type")` (case-insensitive), `req.cookie("SID")`, `req.mediaType()`, `req.body`, `req.id`,
`req.context` (filters pass data to the handler).

## 3. Response

```zig
var res = Response.init(.created, json);
try res.mediaType(arena, .application_json);
try res.header(arena, "Cache-Control", "no-store");   // replaces
try res.cookie(arena, Cookie.session("SID", token));  // accumulates
Response.noContent();
Response.stream(writeEvents, ctx);                    // chunked: chunks.write(bytes)
```

## 4. Rules for agents

1. No JSON, routes or domain errors here.
2. Headers always via `get`/`add`/`set` (names are lower case internally).
3. Every allocation of an exchange goes in its arena (`arena` parameter); it dies when the response is written.
4. Body limit is `Limits.max_body` (default 1 MiB → 413), or what `Limits.body_of` says of the method and path; head limit `max_head` / `max_fields` → 431.

## 5. Lifecycle of an exchange (`Server.exchange`)

1. Parse. Failure → `statusOf`: 400 malformed, 405 method outside `Method` (e.g. TRACE), 413 body too large,
   431 head too large; `ConnectionClosed`/`ReadFailed`/`OutOfMemory` → nothing is written, connection ends.
2. `req.id` = new UUID v4, always the server's; echoed in `x-request-id`. The client's value is never trusted.
3. Chain: filters then handler; error → `on_failure`.
4. Write: `content-length` for bytes (absent for 1xx/204/304), `transfer-encoding: chunked` for streams, `connection` by
   the request's `Connection` field (keep-alive by default). HEAD sends fields without the body.
5. No thread of its own. The listener and every connection are `Wait`s parked on the reactor; a thread of the shared pool
   takes one only when it has bytes to serve (accepts up to 64 at once; serves the pipelined requests, or the frames of
   HTTP/2, that are buffered, at most 64 in a row: with more it parks for 1 ms, so that one connection never keeps a
   thread from the others), then parks it again. A connection ends when a request asks to close, the peer goes away, a read or write fails or takes
   longer than `request_timeout_ms`, a request does not arrive within `arrival_timeout_ms`, or it is silent for `keep_alive_timeout_ms` (trace "closing a connection idle for
   N ms"). Connection buffers (12 KiB each) come from an `ObjectPool` named `http`; with all of them lent, accepting
   pauses (warning once) until one comes back. A refused accept (e.g. `EMFILE`) is warned once, until one goes through, and tried again
   every 10 ms. Connections have Nagle off (`TCP_NODELAY`).
   Linux only.

## 6. Parser details

- Line ends: `\r\n` only, in the head, the chunk sizes and the trailers, of requests and replies: a bare `\n` → 400
  (smuggling, CVE-2025-22871 class). Version must be `HTTP/1.x`. Fields: `name: value`, value trimmed.
- `Content-Length` and `Transfer-Encoding` together, or either of them twice → 400 (smuggling). Lengths and chunk sizes
  are digits only (`number`): `parseInt` alone takes `+5` and `1_0`. Only `chunked` is accepted; extensions ignored,
  trailers read and dropped, 16 KiB of both at most in a request (→ 431).
- `readLine` answers a slice of the reader's buffer: the next read may overwrite it, so what outlives the line (the target,
  the fields) is copied to the arena first (observed).
- The reader's buffer bounds the longest line (`StreamTooLong` → 431). The server uses 8 KiB.
- The memory of a body follows what arrived, not its `Content-Length` nor the size of a chunk (`readInto`).
- Query: `+` is a space; path: it is not. A bad `%XX` → 400.

## 7. Client

```zig
var client = Client.init(gpa, io, .{ .host = "api.local", .port = 8080, .timeout_ms = 10_000 });
defer client.deinit();
const reply = try client.send(arena, .{ .method = .post, .path = "/ledgers/7/changes", .body = bytes,
                                        .headers = &.{.{ .name = "content-type", .value = "application/x-protobuf" }} });
reply.status; reply.header("x-request-id"); reply.body;   // everything in `arena`
```

- Plain HTTP only: the TLS is the reverse proxy's, in front of the server.
- HTTP/1.1: a reply without `Content-Length` nor chunks has its body read to the end of the connection, up to `max_body`,
  and the connection is not reused.
- `Protocol.auto` (default): the first connection opens with the preface of HTTP/2. A server that does not answer with
  its SETTINGS (an HTTP/1.1 server answers 400, or closes) gets a new connection in HTTP/1.1, and `client.spoken` stays
  `.http1` from then on. `Protocol.http1` never tries HTTP/2.
- One call at a time, on one connection kept between calls (HTTP/1.1: unless the server says `connection: close`;
  HTTP/2: until GOAWAY). A call that fails on a connection already used (the server closed it while idle) is sent again (a call that writes only when the server left without answering it; a timeout never resends a `POST`),
  once, on a new connection.
- `timeout_ms` (10000; 0 = none) bounds each read and write, and connecting unless `connect_timeout_ms` says otherwise; writes go in pieces of 16 KiB so that one
  write cannot outlast it.
- Errors: `Unreachable` (refused, no route, timed out, closed midway: the server cannot be reached now),
  `BadResponse` (not HTTP), `InvalidCall`, `HeadTooLarge`, `BodyTooLarge` (`ClientConfig.limits`; body 64 MiB), `OutOfMemory`.
  Any error closes the connection.
- The caller's fields go as given; `host`, `content-length` and the fields of the connection are the client's.

## 8. Not done (Java `protocol.http` has it)

Multipart, HTTPS, `HTTPSession`, correlation by the client's `X-REQUEST-ID` (the id is always the server's),
compression. HEAD reaches the handler as `.head` (the handler decides; only the body is
dropped on write).
