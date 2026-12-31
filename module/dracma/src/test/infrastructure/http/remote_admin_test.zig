//! The facade of Administração in the client mode, over the routes of the server (`api.zig`), through a transport
//! that can also be down, fail, or answer what the test says.
const std = @import("std");
const equal = std.testing.expectEqual;
const equalText = std.testing.expectEqualStrings;
const expect = std.testing.expect;
const gpa = std.testing.allocator;

const apis = @import("api.zig");
const http = @import("commons/protocol/http.zig");
const remotes = @import("infrastructure/http/client/remote.zig");
const RemoteAccessFacade = @import("infrastructure/http/client/remote_access_facade.zig").RemoteAccessFacade;
const RemoteAdminFacade = @import("infrastructure/http/client/remote_admin_facade.zig").RemoteAdminFacade;

const Loop = struct {
    api: *apis.Api,
    down: bool = false,
    fail: bool = false,
    canned: ?http.Reply = null,

    fn transport(self: *Loop) remotes.Transport {
        return .{ .context = self, .send_fn = send };
    }

    fn send(context: *anyopaque, arena: std.mem.Allocator, call: http.Call) remotes.Error!http.Reply {
        const self: *Loop = @ptrCast(@alignCast(context));
        if (self.down) return error.Unreachable;
        if (self.fail) return error.Failed;
        if (self.canned) |reply| return reply;
        var token: ?[]const u8 = null;
        for (call.headers) |field| {
            if (std.mem.eql(u8, field.name, "authorization")) token = field.value["Bearer ".len..];
        }
        const response = self.api.callIn(arena, call.method, call.path, token, call.body) catch return error.Failed;
        return .{ .status = response.status, .body = response.body.bytes };
    }
};

const Setup = struct {
    api: apis.Api,
    loop: Loop,
    remote: remotes.Remote,
    access: RemoteAccessFacade,
    admin: RemoteAdminFacade,

    fn init(self: *Setup) !void {
        try self.api.init();
        self.loop = .{ .api = &self.api };
        self.remote = .{ .gpa = gpa, .transport = self.loop.transport() };
        self.access = .{ .remote = &self.remote };
        self.admin = .{ .remote = &self.remote };
    }

    fn deinit(self: *Setup) void {
        self.access.deinit();
        self.remote.deinit();
        self.api.deinit();
    }
};

test "the mode and the health go to the server, with the session of Entrar" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const scratch = setup.api.allocator();
    try expect(setup.access.facade().signIn("529.982.247-25", "segredo123").done.admin);
    const facade = setup.admin.facade();

    try equal(@as(i64, 0), facade.state(scratch).done.remaining_ms);
    try equalText("admin.sudo.required", facade.report(scratch).refused.key);
    try equalText("admin.password.refused", facade.enter(scratch, "errada").refused.key);
    setup.api.open.succeeded("52998224725");
    const entered = facade.enter(scratch, "segredo123").done;
    try equal(@as(i64, 15 * 60_000), entered.remaining_ms);
    try equal(@as(u64, 15 * 60_000), entered.lasts_ms);
    try equalText("Processo", facade.report(scratch).done.cards[0].title);
    facade.leave();
    try equalText("admin.sudo.required", facade.report(scratch).refused.key);
    // With a session, a server out of reach is asked, and does not matter; without one it is not even asked.
    setup.loop.down = true;
    facade.leave();
}

test "a server down or failing is refused as the client says it; leaving is quiet" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const scratch = setup.api.allocator();
    const facade = setup.admin.facade();
    setup.loop.down = true;
    try equalText("server.unreachable", facade.state(scratch).refused.key);
    try equalText("server.unreachable", facade.enter(scratch, "x").refused.key);
    try equalText("server.unreachable", facade.report(scratch).refused.key);
    facade.leave();
    setup.loop.down = false;
    setup.loop.fail = true;
    try equalText("server.failed", facade.report(scratch).refused.key);
}

test "a report that cannot be kept for lack of memory is refused as failed" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const scratch = setup.api.allocator();
    const facade = setup.admin.facade();
    const health = @import("application/admin.zig").health;
    const wire = @import("infrastructure/http/wire/admin_wire.zig");
    const samples = @import("../../application/admin/samples.zig");
    const sent = try wire.of(scratch, try health.report(scratch, samples.server));
    setup.loop.canned = .{ .status = .ok, .body = try apis.encode(scratch, sent) };
    var counting: std.testing.FailingAllocator = .init(scratch, .{});
    _ = facade.report(counting.allocator()).done;
    // The last allocation is the one of the notices, once the reply is read.
    var failing: std.testing.FailingAllocator = .init(scratch, .{ .fail_index = counting.alloc_index - 1 });
    try equalText("server.failed", facade.report(failing.allocator()).refused.key);
}

test "the code of a CPF is generated on the server; refused or out of reach, it is said" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const scratch = setup.api.allocator();
    _ = setup.access.facade().signIn("529.982.247-25", "segredo123").done;
    const facade = setup.admin.facade();
    const issue = facade.code_fn.?;

    try equalText("admin.sudo.required", issue(facade.context, scratch, "111.444.777-35").refused.key);
    _ = facade.enter(scratch, "segredo123").done;
    const made = issue(facade.context, scratch, "11144477735").done;
    try equalText("111.444.777-35", made.login);
    try equal(@as(usize, 9), made.code.len);
    setup.loop.down = true;
    try equalText("server.unreachable", issue(facade.context, scratch, "11144477735").refused.key);
}

test "the pause between reloads is kept on the server, which refuses the next F5 for that long" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const scratch = setup.api.allocator();
    const access = setup.access.facade();
    _ = access.signIn("529.982.247-25", "segredo123").done;
    const facade = setup.admin.facade();
    const keep = facade.reload_pause_fn.?;
    try equalText("admin.sudo.required", keep(facade.context, scratch, "9").refused.key);
    try equal(@as(u32, 5), facade.enter(scratch, "segredo123").done.reload_pause_s);
    try equal(@as(u32, 60), keep(facade.context, scratch, "60").done);
    try expect(access.reload() == null);
    const why = access.reload().?;
    try equalText("shell.reload.wait", why.key);
    try equal(@as(u2, 1), why.count);
    try equalText("seconds", why.names[0]);
    try expect(try std.fmt.parseInt(u32, why.params[0].text, 10) > 5);
    const long = keep(facade.context, scratch, "61").refused;
    try equalText("min", long.names[0]);
    try equalText("60", long.params[1].text);
    setup.loop.down = true;
    try equalText("server.unreachable", keep(facade.context, scratch, "9").refused.key);
    try equalText("server.unreachable", access.reload().?.key);
}

test "the totals are recalculated on the server; refused, failing or out of reach, it is said" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const scratch = setup.api.allocator();
    _ = setup.access.facade().signIn("529.982.247-25", "segredo123").done;
    const facade = setup.admin.facade();
    try expect(facade.every_ledger);
    try equalText("admin.sudo.required", facade.recount(scratch).refused.key);
    _ = facade.enter(scratch, "segredo123").done;
    try equal(@as(u32, 3), facade.recount(scratch).done.ledgers);
    try equalText("0", facade.report(scratch).done.totals.?.fixed);
    setup.api.totals.fails = true;
    try equalText("admin.totals.failed", facade.recount(scratch).refused.key);
    setup.loop.down = true;
    try equalText("server.unreachable", facade.recount(scratch).refused.key);
}
