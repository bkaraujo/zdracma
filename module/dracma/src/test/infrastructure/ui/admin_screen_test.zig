//! Administração, after the approved prototype: in the menu of an administrator after Livro e membros; the
//! password typed again (Confirme sua senha); in the mode, the warning with Sair do modo administrador, the cards, the
//! requests by minute and the recent warnings filtered by level; the reading every 5 s and on Atualizar; the end of
//! the mode. Over the screens of access with a directory in memory, and a facade of the mode the test drives.
const std = @import("std");
const Allocator = std.mem.Allocator;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const gpa = std.testing.allocator;
const strings = std.testing.expectEqualStrings;

const samples = @import("../../application/admin/samples.zig");
const memory = @import("../../application/memory_access.zig");
const health = @import("application/admin.zig").health;
const facades = @import("application/ports/admin_facade.zig");
const refusals = @import("domain/shared.zig").refusal;
const gates = @import("infrastructure/ui/screens/access/gate.zig");
const admins = @import("infrastructure/ui/screens/admin/admin.zig");
const locals = @import("infrastructure/ui/screens/facade/local/local_access_facade.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const desks = @import("support/desk.zig");
const Desk = desks.Desk;

const window = uis.Id.root.child("access");
const sign_in = window.child("column").child("sign_in");
const choose = window.child("scroll").child("inner");
const page = desks.content.child("screen").child("inner");
const foot = desks.side.child("foot");
const dialog = uis.Id.root.child("sudo").child("card");

const lasts = 15 * 60_000;

/// The mode as a server would keep it, in the time of the desk.
const Fake = struct {
    now: *const i64,
    until: i64 = 0,
    refuse_state: bool = false,
    refuse_report: bool = false,
    /// The session ended on the server.
    over: bool = false,
    sample: health.Sample = samples.server,
    reads: u32 = 0,
    /// The mode that ends as soon as it begins.
    instant: bool = false,
    /// What the next recalculation finds, why it is refused, and the last one.
    fixed: u32 = 0,
    refuse_recount: []const u8 = "",
    totals: ?@import("application/admin.zig").totals.Shown = null,

    fn facade(self: *Fake) facades.AdminFacade {
        return .{ .context = self, .state_fn = state, .enter_fn = enter, .leave_fn = leave, .report_fn = report, .recount_fn = recount };
    }

    fn of(context: *anyopaque) *Fake {
        return @ptrCast(@alignCast(context));
    }

    fn sudo(self: *Fake) facades.Sudo {
        return .{ .remaining_ms = @max(self.until - self.now.*, 0), .until = "10:57", .lasts_ms = lasts, .reload_pause_s = 5 };
    }

    fn state(context: *anyopaque, _: Allocator) refusals.Outcome(facades.Sudo) {
        const self = of(context);
        if (self.over) return .{ .refused = refusals.Refusal.rule("access.session.expired") };
        if (self.refuse_state) return .{ .refused = refusals.Refusal.rule("storage.unavailable") };
        return .{ .done = self.sudo() };
    }

    fn enter(context: *anyopaque, _: Allocator, password: []const u8) refusals.Outcome(facades.Sudo) {
        const self = of(context);
        if (self.over) return .{ .refused = refusals.Refusal.rule("access.session.expired") };
        if (!std.mem.eql(u8, password, "segredo123")) return .{ .refused = refusals.Refusal.rule("admin.password.refused") };
        self.until = if (self.instant) self.now.* else self.now.* + lasts;
        return .{ .done = self.sudo() };
    }

    fn leave(context: *anyopaque) void {
        of(context).until = 0;
    }

    fn report(context: *anyopaque, scratch: Allocator) refusals.Outcome(health.Report) {
        const self = of(context);
        self.reads += 1;
        if (self.over) return .{ .refused = refusals.Refusal.rule("access.session.expired") };
        if (self.refuse_report) return .{ .refused = refusals.Refusal.rule("server.failed") };
        if (self.until <= self.now.*) return .{ .refused = refusals.Refusal.rule("admin.sudo.required") };
        var out = health.report(scratch, self.sample) catch unreachable;
        out.totals = self.totals;
        return .{ .done = out };
    }

    fn recount(context: *anyopaque, _: Allocator) refusals.Outcome(@import("application/admin.zig").totals.Recount) {
        const self = of(context);
        if (self.refuse_recount.len > 0) return .{ .refused = refusals.Refusal.rule(self.refuse_recount) };
        const fixed = if (self.fixed == 0) "0" else "4";
        self.totals = .{ .when = "hoje, 09:05", .ledgers = "3", .fixed = fixed, .duration = "0,42 s", .wrong = self.fixed > 0 };
        return .{ .done = .{ .ledgers = 3, .fixed = self.fixed } };
    }
};

const Setup = struct {
    desk: Desk,
    store: memory.MemoryAccess = .{},
    local: locals.LocalAccessFacade = undefined,
    gate: gates.Gate = undefined,
    fake: Fake = undefined,
    administration: admins.Administration = undefined,

    fn init(self: *Setup, admin: bool) !void {
        self.* = .{ .desk = undefined };
        try self.desk.init(true);
        try self.desk.example(.home);
        self.local = .{ .use_case = .{ .directory = self.store.directory() }, .admins = if (admin) &.{"529.982.247-25"} else &.{} };
        self.gate = .init(gpa, self.local.facade());
        self.desk.application.gate = &self.gate;
        self.fake = .{ .now = &self.desk.now };
        self.administration = .init(gpa, self.fake.facade());
        self.desk.application.administration = &self.administration;
        try self.desk.draw();
        try self.desk.draw();
        try self.type_(sign_in.child("login"), "52998224725");
        try self.type_(sign_in.child("password"), "segredo123");
        try self.desk.click(sign_in.child("enter"));
        try self.desk.click(choose.child("ledgers").at(0));
    }

    fn deinit(self: *Setup) void {
        self.administration.deinit();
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

    /// Administração open and the password typed again.
    fn enter(self: *Setup) !void {
        try self.desk.click(foot.child("admin"));
        try self.type_(dialog.child("password"), "segredo123");
        try self.desk.key(.enter);
    }
};

test "the menu of an administrator: Administração after Livro e membros, only for an administrator" {
    var setup: Setup = undefined;
    try setup.init(true);
    defer setup.deinit();
    const desk = &setup.desk;
    var y: i32 = 0;
    for ([_][]const u8{ "conflicts", "ledger", "admin" }) |name| {
        const where = desk.rect(foot.child(name));
        try expect(where.w > 0 and where.y > y);
        y = where.y;
    }

    const shells = @import("infrastructure/ui/shell/shell.zig");
    try strings("Administração", shells.titles.get(.admin));
    try desk.click(foot.child("admin"));
    try equal(shells.Screen.admin, desk.application.shell.screen);
    for ([_][]const u8{ "period", "find", "action" }) |part| try equal(@as(i32, 0), desk.rect(desks.tools.child(part)).w);

    var other: Setup = undefined;
    try other.init(false);
    defer other.deinit();
    try equal(@as(i32, 0), other.desk.rect(foot.child("admin")).w);
    other.desk.application.shell.screen = .admin;
    try other.desk.draw();
    try equal(shells.Screen.home, other.desk.application.shell.screen);
}

test "opening it asks the password again; Cancelar leaves the card that asks it; the right one enters the mode" {
    var setup: Setup = undefined;
    try setup.init(true);
    defer setup.deinit();
    const desk = &setup.desk;
    try desk.click(foot.child("admin"));
    try equal(admins.Phase.asking, setup.administration.phase);
    try expect(desk.rect(dialog).w > 0);
    try desk.click(dialog.child("actions").child("cancel"));
    try equal(admins.Phase.locked, setup.administration.phase);
    try expect(desk.rect(page.child("locked")).w > 0);

    try desk.click(page.child("locked").child("card").child("ask"));
    try desk.click(dialog.child("actions").child("confirm"));
    try strings("Senha incorreta.", setup.administration.said.text());
    try setup.type_(dialog.child("password"), "errada");
    try desk.key(.enter);
    try strings("Senha incorreta.", setup.administration.said.text());
    try setup.type_(dialog.child("password"), "segredo123");
    try strings("", setup.administration.said.text());
    try desk.click(dialog.child("actions").child("confirm"));
    try equal(admins.Phase.on, setup.administration.phase);
    try strings("Modo administrador ativo até 10:57", setup.toast());
    try equal(@as(usize, 0), setup.administration.password.slice().len);
}

test "in the mode: the warning, the cards, the minutes and the warnings by level; Atualizar and every 5 s" {
    var setup: Setup = undefined;
    try setup.init(true);
    defer setup.deinit();
    const desk = &setup.desk;
    try setup.enter();
    try expect(desk.rect(page.child("banner")).w > 0);
    try expect(desk.rect(page.child("minutes")).w > 0);
    try expect(desk.rect(page.child("notices").at(0)).w > 0);
    try expect(desk.rect(page.at(0).at(0)).w > 0);
    try expect(desk.rect(page.at(3).at(5)).w > 0);
    const reads = setup.fake.reads;

    try desk.click(page.child("tools").child("refresh"));
    try strings("Saúde atualizada", setup.toast());
    try equal(reads + 1, setup.fake.reads);
    try equal(@as(?i64, desk.now + admins.refresh_ms), setup.administration.wake(desk.now));
    try expect(desk.application.app().wake() != null);
    try desk.wait(admins.refresh_ms);
    try equal(reads + 2, setup.fake.reads);
    // F5 is Atualizar.
    try desk.key(.f5);
    try strings("Saúde atualizada", setup.toast());
    try equal(reads + 3, setup.fake.reads);

    // The list is at the foot of the screen: scrolled to it.
    setup.administration.offset = 10_000;
    try desk.draw();
    try desk.draw();
    try desk.click(page.child("notices").child("level").child("list"));
    try desk.write("Err");
    try desk.key(.enter);
    try equal(@as(usize, 2), setup.administration.chosen);
    try expect(desk.rect(page.child("notices").at(0)).w > 0);
    try equal(@as(i32, 0), desk.rect(page.child("notices").at(1)).w);
    setup.administration.chosen = 1;
    try desk.draw();
    try expect(desk.rect(page.child("notices").at(1)).w > 0);
    try expect(admins.matches(0, .failure));

    setup.fake.refuse_report = true;
    setup.administration.offset = 0;
    try desk.draw();
    try desk.draw();
    try desk.click(page.child("tools").child("refresh"));
    try strings("O servidor não conseguiu atender o pedido.", setup.administration.failed.text());
    // A notice, not a line on the screen: the cards stay where they were.
    try equal(@as(i32, 0), desk.rect(page.child("failed")).w);
    const toasts = &desk.application.preferences.toasts;
    const told = toasts.count;
    try strings("O servidor não conseguiu atender o pedido.", toasts.text(told - 1));
    try desk.click(page.child("tools").child("refresh"));
    try equal(told, toasts.count);
}

test "the end of the mode, Sair do modo administrador, and Sair of the session" {
    var setup: Setup = undefined;
    try setup.init(true);
    defer setup.deinit();
    const desk = &setup.desk;
    try setup.enter();
    try desk.click(page.child("banner").child("leave"));
    try equal(admins.Phase.locked, setup.administration.phase);
    try strings("Modo administrador encerrado", setup.toast());
    try equal(@as(?i64, null), setup.administration.wake(desk.now));

    try desk.click(page.child("locked").child("card").child("ask"));
    try setup.type_(dialog.child("password"), "segredo123");
    try desk.key(.enter);
    try desk.wait(lasts);
    try equal(admins.Phase.expired, setup.administration.phase);
    try desk.click(page.child("locked").child("card").child("ask"));
    try desk.key(.escape);
    try equal(admins.Phase.expired, setup.administration.phase);

    try desk.click(page.child("locked").child("card").child("ask"));
    try setup.type_(dialog.child("password"), "segredo123");
    try desk.key(.enter);
    try equal(admins.Phase.on, setup.administration.phase);

    try desk.click(desks.side.child("footer").child("scheme").child("sign_out"));
    try equal(admins.Phase.unknown, setup.administration.phase);
}

test "a mode already on is shown at once; a state that cannot be read is said on the dialog" {
    var setup: Setup = undefined;
    try setup.init(true);
    defer setup.deinit();
    const desk = &setup.desk;
    setup.fake.until = desk.now + lasts;
    try desk.click(foot.child("admin"));
    try equal(admins.Phase.on, setup.administration.phase);
    setup.fake.until = desk.now;
    try desk.click(page.child("tools").child("refresh"));
    try equal(admins.Phase.expired, setup.administration.phase);

    try setup.administration.reset();
    setup.fake.refuse_state = true;
    try desk.draw();
    try strings("Não foi possível acessar o banco de dados", setup.administration.said.text());
}

test "standalone: no minutes nor warnings; the pool full in attention; a mode that ends as it begins stays locked" {
    var setup: Setup = undefined;
    try setup.init(true);
    defer setup.deinit();
    const desk = &setup.desk;
    setup.fake.sample = samples.standalone;
    try setup.enter();
    try equal(@as(i32, 0), desk.rect(page.child("minutes")).w);
    try expect(desk.rect(page.child("notices").child("none")).w > 0);

    setup.fake.sample = samples.full;
    try desk.click(page.child("tools").child("refresh"));
    try expect(desk.rect(page.child("minutes")).w > 0);

    try desk.click(page.child("banner").child("leave"));
    setup.fake.instant = true;
    try desk.click(page.child("locked").child("card").child("ask"));
    try setup.type_(dialog.child("password"), "segredo123");
    try desk.key(.enter);
    try equal(admins.Phase.locked, setup.administration.phase);
}

const totals_card = page.child("totals");
const recount_dialog = uis.Id.root.child("recount").child("card");

/// Recalcular totalizadores, confirmed on its dialog.
fn recalculate(desk: *Desk) !void {
    try desk.click(totals_card.child("run"));
    try desk.click(recount_dialog.child("actions").child("confirm"));
    try desk.draw();
    try desk.draw();
}

test "Manutenção: the totals are recalculated once confirmed, and the last recalculation shows" {
    var setup: Setup = undefined;
    try setup.init(true);
    defer setup.deinit();
    const desk = &setup.desk;
    const maintenance = &setup.administration.maintenance;
    try setup.enter();
    try desk.click(page.child("tabs").at(1));
    try desk.draw();
    try equal(@as(i32, 0), desk.rect(page.child("tools")).w);
    const result = totals_card.child("result");
    try expect(desk.rect(result.child("none")).w > 0);
    const height = desk.rect(totals_card).h;

    try desk.click(totals_card.child("run"));
    try desk.click(recount_dialog.child("actions").child("cancel"));
    try expect(!maintenance.confirming and setup.fake.totals == null);
    try desk.click(totals_card.child("run"));
    try desk.key(.escape);
    try expect(!maintenance.confirming and setup.fake.totals == null);

    try recalculate(desk);
    try strings("Totalizadores recalculados: nada a corrigir", setup.toast());
    try expect(desk.rect(result.at(3)).w > 0);
    // The place is always there: nothing moves when it fills.
    try expect(desk.rect(totals_card).h - height <= 8);
    // While the health was not read, nothing is said of it.
    setup.administration.report = null;
    try desk.draw();
    try equal(@as(i32, 0), desk.rect(result.at(0)).w + desk.rect(result.child("none")).w);
    setup.fake.fixed = 1;
    try recalculate(desk);
    try strings("Totalizadores recalculados: 1 corrigido", setup.toast());
    setup.fake.fixed = 4;
    setup.administration.facade.every_ledger = false;
    try recalculate(desk);
    try strings("Totalizadores recalculados: 4 corrigidos", setup.toast());
    try expect(setup.administration.report.?.totals.?.wrong);

    setup.fake.refuse_recount = "admin.totals.failed";
    try recalculate(desk);
    try strings("O recálculo falhou no banco. Os livros já conferidos ficaram certos; tente de novo.", setup.toast());
    setup.fake.refuse_recount = "admin.sudo.required";
    try recalculate(desk);
    try equal(admins.Phase.expired, setup.administration.phase);
    try expect(!setup.administration.expired);
}

test "Manutenção: a session that ended on the server is known by the recalculation too" {
    var setup: Setup = undefined;
    try setup.init(true);
    defer setup.deinit();
    try setup.enter();
    try setup.desk.click(page.child("tabs").at(1));
    setup.fake.refuse_recount = "access.session.expired";
    try setup.desk.click(totals_card.child("run"));
    try setup.desk.click(recount_dialog.child("actions").child("confirm"));
    try setup.desk.draw();
    try expect(setup.administration.expired or setup.gate.phase == .sign_in);
}

test "Manutenção: on the runner, the button waits, and the dialog closes with the mode" {
    const runners = @import("infrastructure/ui/shell/runner.zig");
    var runner: runners.Runner = .{ .gpa = gpa, .io = std.testing.io };
    var setup: Setup = undefined;
    try setup.init(true);
    defer setup.deinit();
    defer runner.deinit();
    const desk = &setup.desk;
    const maintenance = &setup.administration.maintenance;
    try setup.enter();
    try desk.click(page.child("tabs").at(1));
    setup.administration.lanes.write = &runner;
    desk.application.queues.write = &runner;
    try recalculate(desk);
    try expect(maintenance.asking.waiting);
    try desk.click(totals_card.child("run"));
    try expect(!maintenance.confirming);
    while (runner.step()) {}
    try desk.draw();
    try expect(!maintenance.asking.waiting);
    // The health that brings it goes on the same queue here.
    while (runner.step()) {}
    try desk.draw();
    try desk.draw();
    try strings("3", setup.administration.report.?.totals.?.ledgers);

    try desk.click(totals_card.child("run"));
    try expect(maintenance.confirming);
    try desk.wait(lasts);
    try equal(admins.Phase.expired, setup.administration.phase);
    try expect(!maintenance.confirming);
}

test "the time left, as the warning says it" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    try strings("falta menos de 1 min", try admins.remaining(arena.allocator(), 59_999));
    try strings("falta 1 min", try admins.remaining(arena.allocator(), 60_000));
    try strings("faltam 15 min", try admins.remaining(arena.allocator(), lasts));
}

test "a session that ended on the server takes the administrator mode with it" {
    var store: @import("../../application/memory_ledgers.zig").MemoryLedgers = .{};
    var setup: Setup = undefined;
    try setup.init(true);
    defer setup.deinit();
    const application = &setup.desk.application;
    application.library = .{ .gpa = gpa, .io = std.testing.io, .store = store.store() };
    try setup.enter();
    try equal(admins.Phase.on, setup.administration.phase);
    application.book.?.expired = true;
    try setup.desk.draw();
    try equal(gates.Phase.sign_in, setup.gate.phase);
    try expect(application.book == null);
    try equal(admins.Phase.unknown, setup.administration.phase);
}

test "Sair ends the mode where it is kept, also from Escolher livro" {
    var setup: Setup = undefined;
    try setup.init(true);
    defer setup.deinit();
    const desk = &setup.desk;
    try setup.enter();
    try desk.click(desks.side.child("footer").child("scheme").child("sign_out"));
    try equal(@as(i64, 0), setup.fake.until);

    try setup.type_(sign_in.child("login"), "52998224725");
    try setup.type_(sign_in.child("password"), "segredo123");
    try desk.click(sign_in.child("enter"));
    try desk.click(choose.child("ledgers").at(0));
    try setup.enter();
    try expect(setup.fake.until > 0);
    try desk.click(desks.side.child("brand"));
    try equal(admins.Phase.on, setup.administration.phase);
    try desk.click(window.child("header").child("sign_out"));
    try equal(@as(i64, 0), setup.fake.until);
    try equal(admins.Phase.unknown, setup.administration.phase);
}

test "a reading that fails waits its time to be tried again" {
    var setup: Setup = undefined;
    try setup.init(true);
    defer setup.deinit();
    const desk = &setup.desk;
    try setup.enter();
    setup.fake.refuse_report = true;
    try desk.wait(admins.refresh_ms);
    const reads = setup.fake.reads;
    for (0..5) |_| try desk.draw();
    try equal(reads, setup.fake.reads);
    try desk.wait(admins.refresh_ms);
    try equal(reads + 1, setup.fake.reads);
}

test "a session that ended is known by the answers of the mode too, and goes back to Entrar" {
    var store: @import("../../application/memory_ledgers.zig").MemoryLedgers = .{};
    var setup: Setup = undefined;
    try setup.init(true);
    defer setup.deinit();
    const desk = &setup.desk;
    desk.application.library = .{ .gpa = gpa, .io = std.testing.io, .store = store.store() };
    for (0..3) |at| {
        if (at > 0) {
            try setup.type_(sign_in.child("password"), "segredo123");
            try desk.click(sign_in.child("enter"));
            try desk.click(choose.child("ledgers").at(0));
        }
        setup.fake.over = at == 0;
        // The state that is asked on the way in, the password, then the health read.
        try desk.click(foot.child("admin"));
        if (at == 1) setup.fake.over = true;
        if (at > 0) {
            try setup.type_(dialog.child("password"), "segredo123");
            try desk.key(.enter);
        }
        if (at == 2) {
            setup.fake.over = true;
            try desk.wait(admins.refresh_ms);
            try desk.draw();
        }
        try desk.draw();
        try equal(gates.Phase.sign_in, setup.gate.phase);
        try strings("A sessão terminou. Entre de novo.", setup.gate.said.text());
        try expect(!setup.administration.expired);
        setup.fake.over = false;
    }
}

test "on the runner, the mode is entered when the answer lands, and nothing more is asked meanwhile" {
    const runners = @import("infrastructure/ui/shell/runner.zig");
    var runner: runners.Runner = .{ .gpa = gpa, .io = std.testing.io };
    var setup: Setup = undefined;
    try setup.init(true);
    defer setup.deinit();
    defer runner.deinit();
    const desk = &setup.desk;
    setup.administration.lanes.write = &runner;
    desk.application.queues.write = &runner;
    try desk.click(foot.child("admin"));
    while (runner.step()) {}
    try desk.draw();
    try desk.draw();
    try setup.type_(dialog.child("password"), "segredo123");
    try desk.key(.enter);
    try equal(admins.Phase.asking, setup.administration.phase);
    const here: gates.Here = .{
        .ui = &desk.application.ui,
        .theme = &desk.application.theme,
        .scratch = desk.keep.allocator(),
        .catalog = null,
        .toasts = &desk.application.preferences.toasts,
        .now = desk.now,
    };
    try setup.administration.ask(here, .state);
    while (runner.step()) {}
    try desk.draw();
    try equal(admins.Phase.on, setup.administration.phase);

    // The code of Criar usuário is asked apart: the card waits for it.
    setup.administration.facade.code_fn = Codes.issue;
    Codes.refuse = "";
    try desk.draw();
    try desk.draw();
    const form = page.child("signup").child("form");
    try setup.type_(form.child("cpf").child("login"), "11144477735");
    try desk.click(form.child("generate"));
    try strings("", setup.administration.signup.code.text());
    while (runner.step()) {}
    try desk.draw();
    try desk.draw();
    try strings("K7QM-4XPD", setup.administration.signup.code.text());
}

/// The code of the client mode: what is refused, and one made.
const Codes = struct {
    var refuse: []const u8 = "";

    fn issue(_: *anyopaque, _: Allocator, login: []const u8) refusals.Outcome(facades.Code) {
        if (refuse.len > 0) return .{ .refused = refusals.Refusal.rule(refuse) };
        if (login.len == 0) return .{ .refused = refusals.Refusal.validation("access.login.invalid") };
        return .{ .done = .{ .code = "K7QM-4XPD", .login = "111.444.777-35", .until = "10:42" } };
    }
};

test "in the client mode, a code of Criar usuário is generated for a CPF, and leaves the screen with the mode" {
    var setup: Setup = undefined;
    try setup.init(true);
    defer setup.deinit();
    const desk = &setup.desk;
    setup.administration.facade.code_fn = Codes.issue;
    Codes.refuse = "";
    try setup.enter();
    const signup = &setup.administration.signup;
    const form = page.child("signup").child("form");

    try desk.click(form.child("generate"));
    try strings("Informe um CPF válido.", signup.said.text());
    try setup.type_(form.child("cpf").child("login"), "11144477735");
    try strings("111.444.777-35", signup.login.slice());
    try desk.click(form.child("generate"));
    try strings("K7QM-4XPD", signup.code.text());
    try strings("Código de cadastro gerado", setup.toast());
    try equal(@as(usize, 0), signup.login.slice().len);

    Codes.refuse = "server.failed";
    try desk.click(form.child("generate"));
    try strings("", signup.code.text());
    Codes.refuse = "access.session.expired";
    signup.code.set("x");
    try desk.click(form.child("generate"));
    try expect(setup.administration.expired);
    setup.administration.expired = false;
    Codes.refuse = "admin.sudo.required";
    try setup.type_(form.child("cpf").child("login"), "1");
    try desk.key(.enter);
    try equal(admins.Phase.expired, setup.administration.phase);
    try strings("", signup.code.text());
}

/// The pause between reloads of the client mode: what is refused, and the one kept.
const Pauses = struct {
    var refuse: []const u8 = "";

    fn keep(_: *anyopaque, _: Allocator, seconds: []const u8) refusals.Outcome(u32) {
        if (refuse.len > 0) return .{ .refused = refusals.Refusal.rule(refuse) };
        return @import("application/access.zig").reload.typed(seconds);
    }
};

test "in the client mode, the pause between reloads shows as the server has it, and Salvar changes it" {
    var setup: Setup = undefined;
    try setup.init(true);
    defer setup.deinit();
    const desk = &setup.desk;
    Pauses.refuse = "";
    try setup.enter();
    try equal(@as(i32, 0), desk.rect(page.child("pause")).w);
    setup.administration.facade.reload_pause_fn = Pauses.keep;
    try desk.draw();
    try desk.draw();
    const pause = &setup.administration.pause;
    const form = page.child("pause").child("form");
    try strings("5", pause.seconds.slice());

    pause.seconds.clear();
    try setup.type_(form.child("box").child("seconds"), "61");
    try desk.click(form.child("save"));
    try strings("Informe a pausa em segundos inteiros, de 1 a 60.", pause.said.text());
    pause.seconds.clear();
    try setup.type_(form.child("box").child("seconds"), "12");
    try strings("", pause.said.text());
    try desk.key(.enter);
    try strings("Pausa entre recargas: 12 s", setup.toast());
    try strings("12", pause.seconds.slice());

    Pauses.refuse = "access.session.expired";
    try desk.click(form.child("save"));
    try expect(setup.administration.expired);
    setup.administration.expired = false;
    Pauses.refuse = "admin.sudo.required";
    try desk.click(form.child("save"));
    try equal(admins.Phase.expired, setup.administration.phase);
}
