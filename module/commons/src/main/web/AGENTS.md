# commons::web — routes and JSON over `protocol/http`

The REST/JSON layer: router with path parameters, JSON bodies bound to Zig types, JSON answers and the `Problem` error
body. It sits on `protocol/http` (never the other way) and uses `lang/json` + `serializer`; it knows no HTML or htmx.
Zig `std` only. Counterpart of the Java `br.commons.web`.

O `dracma` usa daqui o roteador, o `Dispatcher`, o `Problem` das recusas genéricas (404/405) e os `StaticFiles`; a API dele
fala Protocol Buffers (`application/x-protobuf`, em `dracma/infrastructure/http/server/answers.zig`), nunca o JSON de
`reply.zig`/`WebRequest.body` (regra do dono: o cliente web usa o próprio protobuf, sem API JSON).

| File | Role |
|---|---|
| `route.zig` | `Route` (`method`, `template`, `produces`, `handler`), `Handler`, `validate`, `capture` |
| `router.zig` | `Router`: `register` (validated), `match` → `Match`, `allow(path)` |
| `request.zig` | `WebRequest`: `http`, `arena`, `pathParam(name)`, `body(T)` |
| `reply.zig` | `send(arena, status, value)`, `ok`, `created`: any Zig value as a JSON answer |
| `problem.zig` | `Problem{status, detail, code}.response(arena)`: the uniform error body |
| `dispatcher.zig` | `Dispatcher.handler()`: the `Config.handler` of `protocol/http/server.zig` |
| `static_files.zig` | `StaticFiles.filter()`: the files of a browser client under a prefix, built in (`File` list) or read from a directory |

## 1. Resource and routes

```zig
fn find(_: ?*anyopaque, req: *WebRequest) anyerror!Response {
    const id = req.pathParam("id") orelse return Problem.of(.bad_request).response(req.arena);
    return reply.ok(req.arena, .{ .id = id });
}
fn create(_: ?*anyopaque, req: *WebRequest) anyerror!Response {
    const order = req.body(NewOrder) catch return Problem.of(.bad_request).response(req.arena);
    return reply.created(req.arena, order);
}

var router = Router.init(gpa);
defer router.deinit();
try router.register(.{ .method = .get, .template = "/api/orders/new", .handler = .{ .call = form } }); // literal first
try router.register(.{ .method = .get, .template = "/api/orders/{id}", .handler = .{ .call = find } });
try router.register(.{ .method = .post, .template = "/api/orders", .handler = .{ .context = &service, .call = create } });
```

`register` returns `error.InvalidTemplate`, `error.DuplicateParameter` or `error.OptionsReserved`; handle it.
Templates: literals and `{name}` (`[A-Za-z][A-Za-z0-9]*`, once per template), one segment each; must start with `/`.

## 2. Server

```zig
var dispatcher: Dispatcher = .{ .router = &router };
var server = http.Server.init(gpa, io, .{ .handler = dispatcher.handler(), .filters = &.{auth} });
try server.start(8080, &reactor);   // see concurrency/AGENTS.md
```

Filters (auth, logging) are `protocol/http` filters and run before the router.

## 2.1 Static files

```zig
var web: StaticFiles = .{ .files = &generated.files, .passthrough = &.{"/api"} };     // built in
var dev: StaticFiles = .{ .directory = .{ .dir = dir, .io = io } };                   // read from disk on each request
var server = http.Server.init(gpa, io, .{ .handler = dispatcher.handler(), .filters = &.{ web.filter(), auth } });
```

- `GET`/`HEAD` under `prefix` (`/static/`) answers the file of that name, else 404; other methods go on.
- Any other `GET`/`HEAD` whose last segment has no dot (`/`, `/extrato`) answers `shell` (`index.html`): the one page of
  the client, so a link to a screen opens it. Paths under `passthrough` go on; `shell = null` turns this off.
- Headers: `content-type` by extension, `etag`, `cache-control: no-cache`, `x-content-type-options: nosniff`; HTML also
  `content-security-policy` (only the server itself). `If-None-Match` with the tag (or `*`, or `W/`) answers 304, no body.
- Built in, only names of the list exist. From the directory, `safe` refuses `..`, `\`, NUL and a leading `/`; the tag
  is a Wyhash of the bytes; a file over `max_size` fails the request. A name the directory does not have is looked for in
  the list. A `name.css` it has only as `name.scss` or `name.sass` is compiled on each request (`lang/scss.zig`); an error
  of the sheet fails the request and is logged with its file and line.
- `File.etag` comes quoted. `dracma` builds its list in `build.zig` (`web_files`, SHA-256 per file; the sheets are compiled by `build/module/sass.zig`).

## 3. Request body

`req.body(T)` parses `req.http.body` as JSON and binds it (`serializer/binding.zig`: structs by field name, missing field =
default or `null` for an optional else `error.MissingField`, slices, enums by name, numbers, `Value`). The client's
`Content-Type` is not consulted. Failures: `error.Syntax` (invalid JSON), `TypeMismatch`, `MissingField`, `InvalidValue`,
`InvalidNumber` — answer them with a 400/422 `Problem`; an empty body is `TypeMismatch` unless `T` is optional.

## 4. Responses

```zig
reply.ok(arena, dto);  reply.created(arena, dto);  reply.send(arena, .accepted, dto);
Response.noContent();
Problem.of(.not_found).response(arena);
(Problem{ .status = .conflict, .detail = "taken", .code = "order.conflict" }).response(arena);
```

Problem body: `{"type":"about:blank","title":<reason>,"status":409,"detail":..,"code":..}` (absent = `null`). Never put
personal data in `detail`.

## 5. Rules for agents

1. One file per resource; its handlers are plain functions, its registration one function taking the `Router`.
2. Specific route before the generic one (`/x/new` before `/x/{id}`): the first that fits wins.
3. Errors to the client are always a `Problem`; a handler `error` becomes a 500 `Problem` (logged, nothing leaked), so
   answer expected failures (validation, not found, conflict) yourself.
4. Do not register `OPTIONS` (refused): the dispatcher answers it from the routes.
5. Register everything before `server.start`: the router is not locked.
6. Allocate in `req.arena`; it dies when the response is written.

## 6. Review checklist

- [ ] `produces` matches the real body (2xx answers with a body are forced to it).
- [ ] No route shadowed by an earlier one.
- [ ] `body(T)` failures answered with a 4xx, not left to become a 500.
- [ ] No dependency on `lang/html` or `lang/htmx`.

---

# Advanced implementation

## 7. Dispatch (`dispatcher.dispatch`)

1. `OPTIONS` → `Router.allow(path)`: empty → 404 `Problem`; else 204 with `allow`.
2. `Router.match(method, path)` scans routes **in registration order**; per route, `capture` compares segments
   (literal `eql`, `{name}` takes any non-empty segment) and requires equal segment counts.
3. Found → handler. On a handler error: logged (`web` scope, with the template of the route, never the path, which comes from
   outside) and a 500 `Problem`. Then, if the status has a body and
   is below 300, `Content-Type` is set to `route.produces`; others pass intact.
4. No match: if another method fits the path → 405 `Problem` + `allow`; otherwise 404 `Problem`.
5. `allow` lists each method once, in registration order, then `OPTIONS`.

## 8. Notes

- Matching splits the **decoded** path: `%2F` in a segment becomes a separator. Do not carry slashes in a parameter.
- A trailing slash is ignored in both template and path, and repeated ones in the template. A path with repeated slashes
  (`//`) matches no route (404), so a filter that compares the path as text sees the route the router does (observed).
- `Route.template` is borrowed; `Param` values point into the request's path.
- `HEAD` reaches the router as `.head`: with no `.head` route it is a 405 (`allow` has no `HEAD`).

## 9. Not done (Java `web` has it)

`consumes` per route and `WebRequest.body` by media type (form, text, multipart), `Router.freeze`, `authenticated`
flag on routes, OpenAPI from the routes, error pages, `@import` inlining of `StaticFiles` stylesheets, preflight as a filter, `Browser` test driver
(tests here drive `Server.exchange` over a fixed reader).

## 10. Extension

| Need                      | Where to change                                          |
|---------------------------|----------------------------------------------------------|
| Automatic HEAD            | `Router.match` (fall back from `.head` to `.get`)        |
| New body format           | `WebRequest.body` (new function, same arena)             |
| Route priority / rules    | `Router.register` (validation) and `match` (order)       |
| Other error body          | `Problem.response`                                       |
