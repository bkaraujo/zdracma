//! What the screens show, in the answer of a change (`kept_views.zig`), and the client that takes it instead of asking
//! (`screen_views.zig`): the bytes are those of the reading after the change, and the ledger is read once.
const std = @import("std");
const equal = std.testing.expectEqual;
const equalText = std.testing.expectEqualStrings;
const expect = std.testing.expect;
const gpa = std.testing.allocator;

const memory = @import("../../application/memory_access.zig");
const Api = @import("api.zig").Api;
const ids = @import("domain/shared/id.zig");
const views = @import("infrastructure/http/client/screen_views.zig");
const ledger_wire = @import("infrastructure/http/wire/ledger_wire.zig");
const View = @import("infrastructure/http/wire/view_wire.zig").View;
const fixture = @import("screens_fixture.zig");

/// Casa with what the fixture writes, and Bruno's token.
fn seeded(api: *Api) ![]const u8 {
    try api.init();
    const sessions = @import("infrastructure/http/server/sessions.zig");
    const opened = try api.open.open(.of(memory.bruno, .{ .login = "x", .name = "X" }, sessions.nowMs(api.open.io)));
    const token = try api.allocator().dupe(u8, &opened);
    try fixture.seed(api, token);
    return token;
}

fn pathOf(api: *Api, rest: []const u8) ![]const u8 {
    return std.mem.concat(api.allocator(), u8, &.{ try api.route("/ledgers/{s}", memory.casa), rest });
}

/// Each view is what its own reading answers now, in the order of `paths`.
fn current(api: *Api, token: []const u8, paths: []const []const u8, found: []const View) !void {
    try equal(paths.len, found.len);
    for (paths, found) |path, view| {
        try equalText(path, view.path);
        const read = try api.call(.get, try pathOf(api, path), token, "");
        try equal(.ok, read.status);
        try std.testing.expectEqualSlices(u8, read.body.bytes, view.body);
    }
}

/// Changes with the views named by `field`, the ledger read once.
fn changed(api: *Api, token: []const u8, field: []const u8) !ledger_wire.Kept {
    const payloads = [_]ledger_wire.Payload{.{ .change = .{ .group_saved = .{ .id = @splat(60), .name = "Obras" } } }};
    const body = try api.encoded(ledger_wire.Change{ .version = api.memory.version, .payloads = &payloads });
    api.views = field;
    defer api.views = "";
    const before = api.memory.loads;
    const answered = try api.call(.post, try pathOf(api, "/changes"), token, body);
    try equal(.ok, answered.status);
    try equal(before + 1, api.memory.loads);
    return api.decoded(ledger_wire.Kept, answered);
}

const evolution = "/evolution?year=2026&day=20808&all=true&planned=true";

test "a change answers what the screens named show with it, as their own reading would, on one reading of the ledger" {
    var api: Api = undefined;
    const token = try seeded(&api);
    defer api.deinit();
    var text: [36]u8 = undefined;
    const value = try std.fmt.allocPrint(api.allocator(), "/evolution/detail?year=2026&day=20808&all=true&column=11&planned=true&account={s}", .{
        ids.text(fixture.mercado, &text),
    });
    const entry = try std.fmt.allocPrint(api.allocator(), "/transactions/{s}", .{ids.text(fixture.imported, &text)});
    const project = try std.fmt.allocPrint(api.allocator(), "/projects/{s}", .{ids.text(fixture.cozinha, &text)});
    const groups = [_][]const []const u8{
        &.{ evolution, value, entry },
        &.{ "/projects", project, "/chart?day=20808", "/budget?year=2026&day=20808" },
        &.{ "/home?span=6&day=20808", "/net-worth?year=2026&day=20808", "/installments?year=2026&month=12", "/statement?year=2026&month=12&show=both&search=S%C3%A1" },
    };
    for (groups) |paths| {
        const kept = try changed(&api, token, try std.mem.join(api.allocator(), " ", paths));
        try equal(api.memory.version, kept.version);
        try current(&api, token, paths, kept.views);
    }

    // The routes of the screens too: Lançar, and Excluir.
    api.views = evolution;

    const screen_wire = @import("infrastructure/http/wire/screen_wire.zig");
    const launch: screen_wire.Launch = .{
        .description = "Pão",
        .cents = 900,
        .day = fixture.day(2026, 12, 9),
        .realized = true,
        .account = fixture.nubank,
        .category = fixture.mercado,
    };
    const launched = try api.decoded(screen_wire.Launched, try api.call(.post, try pathOf(&api, "/transactions"), token, try api.encoded(launch)));
    try current(&api, token, &.{evolution}, launched.views);
    const address = try std.fmt.allocPrint(api.allocator(), "/transactions/{s}", .{ids.text(launched.transaction, &text)});
    const removed = try api.decoded(screen_wire.Launched, try api.call(.delete, try pathOf(&api, address), token, ""));
    try current(&api, token, &.{evolution}, removed.views);
    try expect(!std.mem.eql(u8, launched.views[0].body, removed.views[0].body));
}

test "what is not a screen, was refused, or is past the most of an answer is left out; none named, none sent" {
    var api: Api = undefined;
    const token = try seeded(&api);
    defer api.deinit();
    try equal(@as(usize, 0), (try changed(&api, token, "")).views.len);
    // No route, a route with more after it, one without its id, a query and a path that cannot be read, what is not there.
    const wrong = [_][]const u8{ "/members", "/chartist", "/transactions/", "/evolution?year=x", "/chart%zz", "/projects/63636363-6363-6363-6363-636363636363" };
    for (wrong) |each| {
        const kept = try changed(&api, token, try std.mem.join(api.allocator(), " ", &.{ each, evolution }));
        try current(&api, token, &.{evolution}, kept.views);
    }
    const many: [6][]const u8 = @splat(evolution);
    const kept = try changed(&api, token, try std.mem.join(api.allocator(), " ", &many));
    try current(&api, token, many[0..4], kept.views);

    // A change refused brings nothing.
    api.views = evolution;
    api.memory.keep_fails = error.Conflict;
    const again: ledger_wire.Payload = .{ .change = .{ .group_saved = .{ .id = @splat(61), .name = "Outro" } } };
    const body = try api.encoded(ledger_wire.Change{ .version = api.memory.version, .payloads = &.{again} });
    try equal(.conflict, (try api.call(.post, try pathOf(&api, "/changes"), token, body)).status);
}

const casa: ids.Id = @splat(1);

test "a change kept is answered even when there is no memory for what the screens show" {
    var api: Api = undefined;
    _ = try seeded(&api);
    defer api.deinit();
    const message = @import("commons/protocol/http/message.zig");
    const kept_views = @import("infrastructure/http/server/kept_views.zig");
    var loaded: @import("application/ports/shared_ledger.zig").Loaded = .{ .replica = api.memory.kept.?, .version = api.memory.version };
    for ([_][]const u8{ "", evolution }) |field| {
        var http: message.Request = .{ .method = .post, .path = "/" };
        try http.headers.add(api.allocator(), "x-dracma-views", field);
        var req: @import("commons/web/request.zig").WebRequest = .{ .http = &http, .arena = std.testing.failing_allocator, .params = &.{} };
        const plain: message.Response = .{ .status = .accepted };
        try equal(.accepted, kept_views.answer(api.screens, &req, &loaded, ledger_wire.Kept{ .version = 1 }, plain).status);
    }
}

const other: ids.Id = @splat(2);

fn ask(shown: *views.ScreenViews, arena: std.mem.Allocator, tag: anytype, path: []const u8, again: bool) !?[]const u8 {
    return shown.take(arena, tag, .{ .ledger = casa, .path = path, .again = again });
}

test "the client names what is on the screen, and takes each answer once, only to draw again what is there" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    var shown: views.ScreenViews = .{ .gpa = gpa };
    defer shown.deinit();
    try equalText("", try shown.names(a, casa));
    try expect(try ask(&shown, a, .evolution, "/evolution?a", false) == null);
    try expect(try ask(&shown, a, .value, "/detail?a", false) == null);
    try expect(try ask(&shown, a, .value, "/detail?b", false) == null);
    try equalText("/evolution?a /detail?b", try shown.names(a, casa));
    try equalText("", try shown.names(a, other));

    const both = [_]View{ .{ .path = "/evolution?a", .body = "1" }, .{ .path = "/detail?b", .body = "2" }, .{ .path = "/gone", .body = "3" } };
    try shown.give(other, &both);
    try expect(try ask(&shown, a, .evolution, "/evolution?a", true) == null);
    try shown.give(casa, &both);
    try equalText("1", (try ask(&shown, a, .evolution, "/evolution?a", true)).?);
    try expect(try ask(&shown, a, .evolution, "/evolution?a", true) == null);
    // A panel opened again asks the server.
    try expect(try ask(&shown, a, .value, "/detail?b", false) == null);
    try expect(try ask(&shown, a, .value, "/detail?b", true) == null);

    // What was not taken is dropped by the next change, and the last answer is the one kept.
    try shown.give(casa, &both);
    _ = try shown.names(a, casa);
    try expect(try ask(&shown, a, .value, "/detail?b", true) == null);
    try shown.give(casa, &both);
    try shown.give(casa, &.{.{ .path = "/detail?b", .body = "4" }});
    try equalText("4", (try ask(&shown, a, .value, "/detail?b", true)).?);

    // Another screen, or another ledger, leaves nothing of the one before.
    try expect(try ask(&shown, a, .home, "/home", false) == null);
    try equalText("/home", try shown.names(a, casa));
    try expect(try shown.take(a, .entry, .{ .ledger = other, .path = "/entry", .again = true }) == null);
    try equalText("/entry", try shown.names(a, other));

    // What does not fit in the field is asked for after.
    const long: [views.field_max]u8 = @splat('x');
    try expect(try shown.take(a, .value, .{ .ledger = other, .path = &long, .again = false }) == null);
    try equalText("/entry", try shown.names(a, other));
}

test "the slots are written only when the connection that uses them lets go" {
    var shown: views.ScreenViews = .{ .gpa = gpa };
    defer shown.deinit();
    const Given = struct {
        fn give(at: *views.ScreenViews) void {
            at.give(other, &.{}) catch {};
        }
    };
    try expect(shown.guard.tryLock());
    const thread = try std.Thread.spawn(.{}, Given.give, .{&shown});
    try std.testing.io.sleep(.fromMilliseconds(20), .awake);
    shown.guard.unlock();
    thread.join();
}
