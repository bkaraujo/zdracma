//! The queues of the app: the reads and the work of this device apart from the changes, so that neither waits for one,
//! and what lands for a question no longer asked is dropped.
const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const gpa = std.testing.allocator;
const io = std.testing.io;

const runners = @import("infrastructure/ui/shell/runner.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const desks = @import("support/desk.zig");
const Desk = desks.Desk;

const window = uis.Id.root.child("access");
const sign_in = window.child("column").child("sign_in");
const first = window.child("scroll").child("inner").child("ledgers").at(0);

fn made(runner: *runners.Runner, desk: *Desk) !void {
    while (runner.step()) {}
    try desk.draw();
    try desk.draw();
}

test "the lists and the opening of a ledger go on the queue of the reads; a ledger no longer wanted is dropped" {
    const memory = @import("../../application/memory_access.zig");
    var directory: memory.MemoryAccess = .{};

    const ledgers = @import("../../application/memory_ledgers.zig");
    var store: ledgers.MemoryLedgers = .{};

    const locals = @import("infrastructure/ui/screens/facade/local/local_access_facade.zig");
    var local: locals.LocalAccessFacade = .{ .use_case = .{ .directory = directory.directory() } };
    var changes: runners.Runner = .{ .gpa = gpa, .io = io };
    var reads: runners.Runner = .{ .gpa = gpa, .io = io };
    var desk: Desk = undefined;
    try desk.init(false);
    defer desk.deinit();

    const gates = @import("infrastructure/ui/screens/access/gate.zig");
    var gate: gates.Gate = .init(gpa, local.facade());
    defer gate.deinit();
    defer changes.deinit();
    defer reads.deinit();
    gate.runner = &changes;
    gate.reads = &reads;
    gate.reader = local.facade();
    const application = &desk.application;
    application.gate = &gate;
    application.queues = .{ .write = &changes, .read = &reads };
    application.library = .{ .gpa = gpa, .io = io, .store = store.store(), .reads = store.store() };
    try desk.draw();
    try desk.draw();

    try desk.click(sign_in.child("login").child("field"));
    try desk.write("52998224725");
    try desk.click(sign_in.child("password").child("field"));
    try desk.write("segredo123");
    try desk.click(sign_in.child("enter"));
    try made(&changes, &desk);
    try equal(gates.Phase.choose, gate.phase);
    // The lists wait on the reads alone.
    try equal(@as(usize, 0), gate.lists.ledgers.len);
    try made(&reads, &desk);
    try expect(gate.lists.ledgers.len > 0);

    // Given up before it lands.
    try desk.click(first);
    try desk.draw();
    gate.choose();
    try desk.draw();
    try made(&reads, &desk);
    try expect(application.book == null and application.loaded == null);

    // Given up and asked again: the first reading is not the one taken.
    try made(&reads, &desk);
    const wanted: @TypeOf(gate.ledger) = .{ .id = @splat(1), .role = .owner };
    gate.ledger = wanted;
    gate.phase = .open;
    try desk.draw();
    gate.choose();
    try desk.draw();
    gate.ledger = wanted;
    gate.phase = .open;
    try desk.draw();
    try expect(reads.step());
    try desk.draw();
    try expect(application.book == null);
    try made(&reads, &desk);
    try expect(application.book != null);
    try expect(application.book.?.runner == &changes);
}

test "a file is read on the queue of this device, apart from the changes" {
    var changes: runners.Runner = .{ .gpa = gpa, .io = io };
    defer changes.deinit();
    var here: runners.Runner = .{ .gpa = gpa, .io = io };
    defer here.deinit();
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.importing);
    desk.application.book.?.runner = &changes;
    desk.application.book.?.local = &here;
    desk.application.queues = .{ .write = &changes, .local = &here };
    const importing = &desk.application.screens.importing;
    try desk.draw();
    try desk.draw();
    try importing.path.set("module/dracma/src/test/fixtures/flash-statement-2026-10.csv");
    try desk.click(desks.content.child("screen").child("file").child("read"));
    try expect(!changes.step());
    try made(&here, &desk);
    try expect(importing.read != null);
}

test "Administração reads the health on the queue of the reads, and asks the rest as a change" {
    const requests = @import("infrastructure/ui/screens/admin/requests.zig");
    const facade: @import("application/ports/admin_facade.zig").AdminFacade = undefined;
    var changes: runners.Runner = .{ .gpa = gpa, .io = io };
    var reads: runners.Runner = .{ .gpa = gpa, .io = io };
    const one: requests.Lanes = .{ .write = &changes };
    try expect(one.of(.{ .report = .{ .asked = false } }, facade).runner == &changes);
    var two: requests.Lanes = .{ .write = &changes, .reads = &reads };
    try expect(two.of(.{ .report = .{ .asked = true } }, facade).runner == &reads);
    try expect(two.of(.state, facade).runner == &changes);
    two.reader = facade;
    try expect(two.of(.{ .report = .{ .asked = true } }, facade).runner == &reads);
}

fn doubled(_: void, _: std.mem.Allocator, value: u32) u32 {
    return value * 2;
}

test "the answer of a question made again in the same place is not taken for the new one" {
    const Asking = runners.Ask(void, u32, u32, doubled);
    var runner: runners.Runner = .{ .gpa = gpa, .io = io };
    defer runner.deinit();
    var asking: Asking = .init(gpa);
    defer asking.deinit();
    try asking.ask(&runner, {}, 1);
    // The screen starts over, and asks again before the first answer lands.
    asking.deinit();
    asking = .init(gpa);
    try asking.ask(&runner, {}, 2);
    try expect(runner.step());
    try expect(runner.drain());
    try expect(asking.waiting and asking.take() == null);
    try expect(runner.step());
    try expect(runner.drain());
    try equal(@as(u32, 4), asking.take().?.result);
}

const Secret = struct { login: []const u8, password: []const u8 };

fn opens(_: void, _: std.mem.Allocator, secret: Secret) bool {
    return std.mem.eql(u8, secret.password, "segredo123");
}

test "a password asked with is used and then wiped, with a runner or without one" {
    const equalText = std.testing.expectEqualStrings;
    const Asking = runners.Ask(void, Secret, bool, opens);
    var runner: runners.Runner = .{ .gpa = gpa, .io = io };
    defer runner.deinit();
    var asking: Asking = .init(gpa);
    defer asking.deinit();
    for ([_]?*runners.Runner{ null, &runner }) |given| {
        try asking.ask(given, {}, .{ .login = "x", .password = "segredo123" });
        if (given) |found| try expect(found.step() and found.drain());
        const answer = asking.take().?;
        try expect(answer.result);
        try equalText("x", answer.args.login);
        try equalText(&@as([10]u8, @splat(0)), answer.args.password);
    }
}
