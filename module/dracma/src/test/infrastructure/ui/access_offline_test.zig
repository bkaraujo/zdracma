//! Entrar of the client mode while the server cannot be reached (the approved prototype): the warning with the server and
//! Tentar de novo, the forms that wait, and the warning that comes when the server goes away while signing in.
const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const gpa = std.testing.allocator;
const strings = std.testing.expectEqualStrings;

const memory = @import("../../application/memory_access.zig");
const access = @import("domain/access/access.zig");
const Refusal = @import("domain/shared/refusal.zig").Refusal;
const gates = @import("infrastructure/ui/screens/access/gate.zig");
const facades = @import("infrastructure/ui/screens/facade/access_facade.zig");
const locals = @import("infrastructure/ui/screens/facade/local/local_access_facade.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const desks = @import("support/desk.zig");
const Desk = desks.Desk;
const fake = @import("support/fake.zig");

var canvas: fake.Canvas(desks.width, desks.height, desks.width) = .{};

const window = uis.Id.root.child("access");
const column = window.child("column");
const sign_in = column.child("sign_in");
const create_user = column.child("create_user");
const offline = window.child("warnings").child("column").child("offline");

/// Whether the server answers; the facade of the client mode says so.
var down = true;
var local_facade: facades.AccessFacade = undefined;

fn claim(_: *anyopaque) facades.Reach {
    return if (down) .offline else .ready;
}

fn signIn(context: *anyopaque, login: []const u8, password: []const u8) facades.SignedIn {
    if (down) return .{ .refused = Refusal.rule("server.unreachable") };
    return local_facade.sign_in_fn(context, login, password);
}

fn createUser(context: *anyopaque, user: access.NewUser) ?Refusal {
    if (down) return Refusal.rule("server.unreachable");
    return local_facade.create_user_fn(context, user);
}

const Setup = struct {
    desk: Desk,
    store: memory.MemoryAccess = .{},
    local: locals.LocalAccessFacade = undefined,
    gate: gates.Gate = undefined,

    fn init(self: *Setup, reachable: bool) !void {
        down = !reachable;
        self.* = .{ .desk = undefined };
        try self.desk.init(true);
        try self.desk.example(.home);
        self.local = .{ .use_case = .{ .directory = self.store.directory() } };
        local_facade = self.local.facade();
        var facade = local_facade;
        facade.claim_fn = claim;
        facade.sign_in_fn = signIn;
        facade.create_user_fn = createUser;
        self.gate = .init(gpa, facade);
        self.gate.server = "dracma.exemplo.com";
        self.desk.application.gate = &self.gate;
        try self.desk.draw();
        try self.desk.draw();
    }

    fn deinit(self: *Setup) void {
        self.gate.deinit();
        self.desk.deinit();
    }

    fn type_(self: *Setup, field: uis.Id, text: []const u8) !void {
        try self.desk.click(field.child("field"));
        try self.desk.write(text);
    }

    fn toast(self: *Setup) []const u8 {
        const toasts = &self.desk.application.preferences.toasts;
        return toasts.text(toasts.count - 1);
    }
};

test "with the server down, Entrar waits with the warning; Tentar de novo goes on once it answers" {
    var setup: Setup = undefined;
    try setup.init(false);
    defer setup.deinit();
    const desk = &setup.desk;
    try expect(setup.gate.offline);
    try desk.check("access_offline", canvas.surface());
    try setup.type_(sign_in.child("login"), "52998224725");
    try setup.type_(sign_in.child("password"), "segredo123");
    try desk.click(sign_in.child("enter"));
    try equal(gates.Phase.sign_in, setup.gate.phase);
    try desk.click(sign_in.child("other").child("create"));
    try equal(gates.Phase.sign_in, setup.gate.phase);
    try desk.click(offline.child("retry"));
    try expect(setup.gate.offline);
    // The warning floats at the top of the window: the form is where it is without it.
    const form = desk.rect(sign_in);
    try expect(desk.rect(offline).y + desk.rect(offline).h <= desk.rect(column).y);
    down = false;
    try desk.click(offline.child("retry"));
    try expect(!setup.gate.offline);
    try strings("Conectado ao servidor", setup.toast());
    try equal(@as(i32, 0), desk.rect(offline).w);
    try equal(form, desk.rect(sign_in));
    try desk.click(sign_in.child("enter"));
    try equal(gates.Phase.choose, setup.gate.phase);
}

test "a server that goes away while signing in or creating a user shows the warning, not a refusal" {
    var setup: Setup = undefined;
    try setup.init(true);
    defer setup.deinit();
    const desk = &setup.desk;
    try expect(!setup.gate.offline);
    try desk.click(sign_in.child("other").child("create"));
    try setup.type_(create_user.child("login"), "11144477735");
    try setup.type_(create_user.child("name"), "Ana Souza");
    try setup.type_(create_user.child("password"), "segredo123");
    try setup.type_(create_user.child("repeat"), "segredo123");
    down = true;
    try desk.click(create_user.child("actions").child("create"));
    try expect(setup.gate.offline);
    try strings("", setup.gate.said.text());
    try equal(gates.Phase.create_user, setup.gate.phase);

    down = false;
    try desk.click(offline.child("retry"));
    try desk.click(create_user.child("actions").child("back"));
    try setup.type_(sign_in.child("login"), "52998224725");
    try setup.type_(sign_in.child("password"), "segredo123");
    down = true;
    try desk.click(sign_in.child("enter"));
    try expect(setup.gate.offline);
    try strings("", setup.gate.said.text());
    try equal(gates.Phase.sign_in, setup.gate.phase);
}
