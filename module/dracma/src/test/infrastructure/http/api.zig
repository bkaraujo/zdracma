//! The API of access, for the tests: the routes behind the guard, as the server answers them, over `MemoryBackend`
//! unless `use` gives another backend.
const std = @import("std");
const Allocator = std.mem.Allocator;
const gpa = std.testing.allocator;

const message = @import("commons/protocol/http/message.zig");
const Method = @import("commons/protocol/http/method.zig").Method;
const server = @import("commons/protocol/http/server.zig");
const Dispatcher = @import("commons/web/dispatcher.zig").Dispatcher;
const Router = @import("commons/web/router.zig").Router;
const ids = @import("domain/shared/id.zig");
const AccessRoutes = @import("infrastructure/http/server/access_routes.zig").AccessRoutes;
const AdminRoutes = @import("infrastructure/http/server/admin_routes.zig").AdminRoutes;
const guards = @import("infrastructure/http/server/guard.zig");
const LedgerRoutes = @import("infrastructure/http/server/ledger_routes.zig").LedgerRoutes;
const ScreenRoutes = @import("infrastructure/http/server/screen_routes.zig").ScreenRoutes;
const sessions = @import("infrastructure/http/server/sessions.zig");
const MemoryBackend = @import("memory_backend.zig").MemoryBackend;

pub const Api = struct {
    arena: std.heap.ArenaAllocator,
    memory: MemoryBackend = .{},
    open: sessions.Sessions,
    router: Router,
    routes: AccessRoutes = undefined,
    ledgers: LedgerRoutes = undefined,
    screens: ScreenRoutes = undefined,
    /// Bruno is the administrator; the health is the server at ease of `domain/admin/samples.zig`.
    admin: AdminRoutes = undefined,
    totals: @import("../../application/memory_totals.zig").MemoryTotals = .{},
    recounts: @import("application/usecases/recounts.zig").Recounts = undefined,
    guard: guards.Guard = undefined,
    dispatcher: Dispatcher = undefined,
    /// Transactions begun, as `MemoryBackend` cannot count them.
    begun: u32 = 0,
    /// What the next calls name of what the screens show; empty, nothing.
    views: []const u8 = "",

    /// Made in place: the routes point at it.
    pub fn init(self: *Api) !void {
        self.* = .{ .arena = .init(gpa), .open = .init(gpa, std.testing.io, .{ .max_failures = 2 }), .router = .init(gpa) };
        self.routes = .{ .sessions = &self.open, .backend = self.memory.backend(), .admins = &admins };
        self.ledgers = .{ .backend = self.memory.backend(), .io = std.testing.io, .device = @splat(99) };
        self.screens = .{ .backend = self.memory.backend(), .io = std.testing.io, .device = @splat(99) };
        self.guard = .{ .sessions = &self.open, .backend = self.memory.backend() };
        self.dispatcher = .{ .router = &self.router };
        try self.routes.register(&self.router);
        try self.ledgers.register(&self.router);
        try self.screens.register(&self.router);
        const probe: @import("application/ports/health_probe.zig").HealthProbe = .{ .context = self, .sample_fn = sample };
        self.recounts = self.totals.recounts();
        self.admin = .{
            .sessions = &self.open,
            .backend = self.memory.backend(),
            .use_case = .{ .admins = &admins, .probe = probe, .recounts = &self.recounts },
        };
        try self.admin.register(&self.router);
    }

    /// The claim of `guard.Guard` as a bool.
    pub fn heldOf(context: *const anyopaque) bool {
        const held: *const bool = @ptrCast(@alignCast(context));
        return held.*;
    }

    pub const admins = [_][]const u8{"529.982.247-25"};

    /// The code of Criar usuário that `codeFor` keeps.
    pub const code = "K7QM-4XPD";

    /// Keeps `code` as the one of the CPF, as an administrator would.
    pub fn codeFor(self: *Api, cpf: []const u8) void {
        const signup_code = @import("domain/access/signup_code.zig");
        self.memory.store.code_hash = signup_code.hash(signup_code.typed(code).?);
        @memcpy(&self.memory.store.code_login, cpf);
    }

    fn sample(_: *anyopaque, _: Allocator) Allocator.Error!@import("domain/admin/health.zig").Sample {
        return @import("../../domain/admin/samples.zig").server;
    }

    /// The routes and the guard over `backend` in place of memory.
    pub fn use(self: *Api, backend: @import("infrastructure/http/server/backend.zig").Backend) void {
        self.routes.backend = backend;
        self.ledgers.backend = backend;
        self.screens.backend = backend;
        self.admin.backend = backend;
        self.guard.backend = backend;
    }

    pub fn deinit(self: *Api) void {
        self.router.deinit();
        self.memory.deinit();
        self.open.deinit();
        self.arena.deinit();
    }

    pub fn allocator(self: *Api) Allocator {
        return self.arena.allocator();
    }

    /// The answer through the guard; `token` in `Authorization`.
    pub fn call(self: *Api, method: Method, path: []const u8, token: ?[]const u8, body: []const u8) !message.Response {
        return self.callIn(self.allocator(), method, path, token, body);
    }

    /// `call`, its request and response in `arena` (one per thread, as the server has one per exchange).
    pub fn callIn(self: *Api, arena: Allocator, method: Method, path: []const u8, token: ?[]const u8, body: []const u8) !message.Response {
        const filters = [_]server.Filter{self.guard.filter()};
        var request: message.Request = .{ .method = method, .path = path, .body = body };
        try target(arena, &request);
        try request.headers.add(arena, "content-type", "application/x-protobuf");
        if (token) |given| try request.headers.add(arena, "authorization", try std.fmt.allocPrint(arena, "Bearer {s}", .{given}));
        if (self.views.len > 0) try request.headers.add(arena, @import("infrastructure/http/wire/view_wire.zig").field, self.views);
        const next: server.Next = .{ .filters = &filters, .handler = self.dispatcher.handler() };
        return next.run(arena, &request);
    }

    /// `call` without a token, its body said to be `content_type` (none: no `Content-Type`).
    pub fn callAs(self: *Api, path: []const u8, content_type: ?[]const u8, body: []const u8) !message.Response {
        const filters = [_]server.Filter{self.guard.filter()};
        var request: message.Request = .{ .method = .post, .path = path, .body = body };
        if (content_type) |value| try request.headers.add(self.allocator(), "content-type", value);
        const next: server.Next = .{ .filters = &filters, .handler = self.dispatcher.handler() };
        return next.run(self.allocator(), &request);
    }

    /// The answer of the routes alone, with `ticket` as if the guard had left it.
    pub fn bypass(self: *Api, method: Method, path: []const u8, ticket: ?*const guards.Ticket, body: []const u8) !message.Response {
        var request: message.Request = .{ .method = method, .path = path, .body = body, .context = @constCast(ticket) };
        try target(self.allocator(), &request);
        const next: server.Next = .{ .filters = &.{}, .handler = self.dispatcher.handler() };
        return next.run(self.allocator(), &request);
    }

    /// `value` in Protocol Buffers.
    pub fn encoded(self: *Api, value: anytype) ![]const u8 {
        return encode(self.allocator(), value);
    }

    /// The body of `response` as a `T`.
    pub fn decoded(self: *Api, comptime T: type, response: message.Response) !T {
        return decode(T, self.allocator(), response);
    }

    /// `/api/v1` and `rest`, with the id in text where `{}` is.
    pub fn route(self: *Api, comptime rest: []const u8, id: ids.Id) ![]const u8 {
        var text: [36]u8 = undefined;
        return std.fmt.allocPrint(self.allocator(), guards.prefix ++ rest, .{ids.text(id, &text)});
    }
};

/// The path and the query of `request.path`, as the server parses them.
fn target(arena: Allocator, request: *message.Request) !void {
    if (std.mem.indexOfScalar(u8, request.path, '?') == null) return;
    try @import("commons/protocol/http/parser.zig").splitTarget(arena, request.path, request);
}

/// `value` in Protocol Buffers, in `arena`.
pub fn encode(arena: Allocator, value: anytype) ![]const u8 {
    const protobuf = @import("commons/protobuf.zig");
    const bytes = try arena.alloc(u8, protobuf.encodedSize(value));
    var out = std.Io.Writer.fixed(bytes);
    try protobuf.encode(&out, value);
    return bytes;
}

/// The body of `response` as a `T`, in `arena`.
pub fn decode(comptime T: type, arena: Allocator, response: message.Response) !T {
    const protobuf = @import("commons/protobuf.zig");
    return protobuf.decode(T, arena, response.body.bytes, .{});
}
