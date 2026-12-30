//! Administração in the standalone mode: the mode kept by the local facade, the password checked by a verifier, the
//! time told by a clock, the health measured by a probe; each of them here a fake the test drives.
const std = @import("std");
const Allocator = std.mem.Allocator;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const strings = std.testing.expectEqualStrings;

const health = @import("domain/admin/health.zig");
const locals = @import("infrastructure/ui/screens/facade/local/local_admin_facade.zig");

pub const Fakes = struct {
    now: i64 = 1_000,
    login: []const u8 = "52998224725",
    password: []const u8 = "segredo123",
    broken: bool = false,
    measured: bool = true,
    totals: @import("memory_totals.zig").MemoryTotals = .{},
    recounts: @import("application/usecases/recounts.zig").Recounts = undefined,

    pub fn verifier(self: *Fakes) locals.Verifier {
        return .{ .context = self, .login_fn = loginOf, .verify_fn = verify };
    }

    pub fn clock(self: *Fakes) locals.Clock {
        return .{ .context = self, .now_fn = nowOf, .text_fn = textOf };
    }

    pub fn probe(self: *Fakes) @import("application/ports/health_probe.zig").HealthProbe {
        return .{ .context = self, .sample_fn = sample };
    }

    fn of(context: *anyopaque) *Fakes {
        return @ptrCast(@alignCast(context));
    }

    fn loginOf(context: *anyopaque) []const u8 {
        return of(context).login;
    }

    fn verify(context: *anyopaque, _: []const u8, password: []const u8) anyerror!bool {
        if (of(context).broken) return error.NoDatabase;
        return std.mem.eql(u8, password, of(context).password);
    }

    fn nowOf(context: *const anyopaque) i64 {
        const self: *const Fakes = @ptrCast(@alignCast(context));
        return self.now;
    }

    fn textOf(_: *const anyopaque, scratch: Allocator, ms_ahead: i64) Allocator.Error![]const u8 {
        return std.fmt.allocPrint(scratch, "+{d}", .{@divTrunc(ms_ahead, 60_000)});
    }

    fn sample(context: *anyopaque, scratch: Allocator) Allocator.Error!health.Sample {
        if (!of(context).measured) return error.OutOfMemory;
        _ = scratch;

        const samples = @import("../domain/admin/samples.zig");
        return samples.standalone;
    }
};

pub const admins = [_][]const u8{"529.982.247-25"};

fn facadeOf(fakes: *Fakes, local: *locals.LocalAdminFacade) @import("application/ports/admin_facade.zig").AdminFacade {
    fakes.recounts = fakes.totals.recounts();
    local.* = .{
        .use_case = .{ .admins = &admins, .probe = fakes.probe(), .recounts = &fakes.recounts },
        .verifier = fakes.verifier(),
        .clock = fakes.clock(),
        .max_failures = 2,
    };
    return local.facade();
}

test "the mode lasts its time from the right password, and the health is shown only in it" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const scratch = arena.allocator();
    var fakes: Fakes = .{};
    var local: locals.LocalAdminFacade = undefined;
    const facade = facadeOf(&fakes, &local);

    const off = facade.state(scratch).done;
    try equal(@as(i64, 0), off.remaining_ms);
    try equal(@as(u64, 15 * 60_000), off.lasts_ms);
    try strings("admin.sudo.required", facade.report(scratch).refused.key);
    try strings("admin.password.empty", facade.enter(scratch, "").refused.key);
    const on = facade.enter(scratch, "segredo123").done;
    try equal(@as(i64, 15 * 60_000), on.remaining_ms);
    try strings("+15", on.until);
    try strings("Conexão e trava", facade.report(scratch).done.cards[1].title);
    fakes.now += 10 * 60_000;
    try equal(@as(i64, 5 * 60_000), facade.state(scratch).done.remaining_ms);
    fakes.measured = false;
    try strings("storage.unavailable", facade.report(scratch).refused.key);
    fakes.now += 5 * 60_000;
    try strings("admin.sudo.required", facade.report(scratch).refused.key);
    _ = facade.enter(scratch, "segredo123");
    facade.leave();
    try equal(@as(i64, 0), facade.state(scratch).done.remaining_ms);
}

test "wrong passwords make it wait; a login not listed and a database that fails are refused" {
    const logger = @import("commons/logger.zig");
    const memory_channel = @import("commons/logger/memory_channel.zig");
    var sink = memory_channel.MemoryChannel.init(std.testing.allocator);
    defer sink.deinit();
    logger.setChannel(sink.channel());
    defer logger.deinit();
    logger.setLevel(.info);
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const scratch = arena.allocator();
    var fakes: Fakes = .{};
    var local: locals.LocalAdminFacade = undefined;
    const facade = facadeOf(&fakes, &local);

    try strings("admin.password.refused", facade.enter(scratch, "errada").refused.key);
    try strings("admin.password.refused", facade.enter(scratch, "errada").refused.key);
    try strings("admin.password.wait", facade.enter(scratch, "segredo123").refused.key);
    fakes.now += 1_000;
    try equal(@as(i64, 15 * 60_000), facade.enter(scratch, "segredo123").done.remaining_ms);
    try equal(@as(u32, 0), local.failures);
    try equal(3, sink.count());
    try std.testing.expect(std.mem.endsWith(u8, sink.line(1), " - administrator mode refused"));
    try std.testing.expect(std.mem.endsWith(u8, sink.line(2), " - administrator mode entered for 900000 ms"));
    fakes.broken = true;
    try strings("storage.unavailable", facade.enter(scratch, "segredo123").refused.key);
    fakes.login = "11144477735";
    try strings("admin.not_admin", facade.enter(scratch, "segredo123").refused.key);
}

test "a time that cannot be told for lack of memory is refused as unavailable" {
    var fakes: Fakes = .{};
    var local: locals.LocalAdminFacade = undefined;
    const facade = facadeOf(&fakes, &local);
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    _ = facade.enter(arena.allocator(), "segredo123");
    var failing: std.testing.FailingAllocator = .init(arena.allocator(), .{ .fail_index = 0 });
    try strings("storage.unavailable", facade.state(failing.allocator()).refused.key);
}

test "the totals are recalculated only in the mode; what it found is in the health, and a wrong sum is a warning" {
    const logger = @import("commons/logger.zig");
    const memory_channel = @import("commons/logger/memory_channel.zig");
    var sink = memory_channel.MemoryChannel.init(std.testing.allocator);
    defer sink.deinit();
    logger.setChannel(sink.channel());
    defer logger.deinit();
    logger.setLevel(.warn);
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const scratch = arena.allocator();
    var fakes: Fakes = .{};
    var local: locals.LocalAdminFacade = undefined;
    const facade = facadeOf(&fakes, &local);
    try expect(!facade.every_ledger);
    try strings("admin.sudo.required", facade.recount(scratch).refused.key);
    _ = facade.enter(scratch, "segredo123");
    try expect(facade.report(scratch).done.totals == null);
    try equal(@as(u32, 3), facade.recount(scratch).done.ledgers);
    try equal(0, sink.count());
    try strings("hoje, 09:05", facade.report(scratch).done.totals.?.when);

    fakes.totals.found.fixed = 2;
    try equal(@as(u32, 2), facade.recount(scratch).done.fixed);
    try expect(std.mem.endsWith(u8, sink.line(0), " - totals recalculated: 2 wrong sums corrected in 3 ledgers"));
    try strings("2", facade.report(scratch).done.totals.?.fixed);
    // One that fails leaves the last one shown.
    fakes.totals.fails = true;
    try strings("admin.totals.failed", facade.recount(scratch).refused.key);
    try strings("2", facade.report(scratch).done.totals.?.fixed);
}

test "the last recalculation is read by one at a time: who comes meanwhile waits" {
    const Asked = struct {
        fn run(recounts: *@import("application/usecases/recounts.zig").Recounts, none: *bool) void {
            none.* = (recounts.shown(std.testing.allocator) catch unreachable) == null;
        }
    };
    var fakes: Fakes = .{};
    var recounts = fakes.totals.recounts();
    var none = false;
    try expect(recounts.guard.tryLock());
    const thread = try std.Thread.spawn(.{}, Asked.run, .{ &recounts, &none });
    std.Io.sleep(std.testing.io, .fromMilliseconds(20), .awake) catch {};
    recounts.guard.unlock();
    thread.join();
    try expect(none);
}
