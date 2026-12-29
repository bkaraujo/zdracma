//! The screens of access over the use case and a directory in memory: Entrar, Criar usuário and Escolher livro before
//! the shell; the brand, Livro e membros in the menu and Sair beside the theme once a ledger is open (the approved prototype).
const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const gpa = std.testing.allocator;
const strings = std.testing.expectEqualStrings;

const memory = @import("../../application/memory_access.zig");
const gates = @import("infrastructure/ui/screens/access/gate.zig");
const locals = @import("infrastructure/ui/screens/facade/local/local_access_facade.zig");
const shells = @import("infrastructure/ui/shell/shell.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const desks = @import("support/desk.zig");
const Desk = desks.Desk;
const fake = @import("support/fake.zig");

var canvas: fake.Canvas(desks.width, desks.height, desks.width) = .{};

const window = uis.Id.root.child("access");
const column = window.child("column");
const sign_in = column.child("sign_in");
const create_user = column.child("create_user");
const main = window.child("scroll").child("inner");
const screen = desks.content.child("screen");
const page = screen.child("inner");

/// The app of the standalone mode: its gate over a directory in memory.
const Setup = struct {
    desk: Desk,
    store: memory.MemoryAccess = .{},
    local: locals.LocalAccessFacade = undefined,
    gate: gates.Gate = undefined,
    /// Whether the database is this app's (the claim).
    free: bool = true,

    fn init(self: *Setup, free: bool) !void {
        self.* = .{ .desk = undefined, .free = free };
        try self.desk.init(true);
        try self.desk.example(.home);
        self.local = .{ .use_case = .{ .directory = self.store.directory() }, .claimer = .{ .context = self, .take_fn = take } };
        self.gate = .init(gpa, self.local.facade());
        self.desk.application.gate = &self.gate;
        try self.desk.draw();
        try self.desk.draw();
    }

    fn deinit(self: *Setup) void {
        self.gate.deinit();
        self.desk.deinit();
    }

    fn take(context: *anyopaque) bool {
        const self: *Setup = @ptrCast(@alignCast(context));
        return self.free;
    }

    /// Typed into a field of a form.
    fn type_(self: *Setup, field: uis.Id, text: []const u8) !void {
        try self.desk.click(field.child("field"));
        try self.desk.write(text);
    }

    /// Signed in, on Escolher livro.
    fn signIn(self: *Setup) !void {
        try self.type_(sign_in.child("login"), "52998224725");
        try self.type_(sign_in.child("password"), "segredo123");
        try self.desk.click(sign_in.child("enter"));
    }

    /// The ledger Casa open, the shell on it.
    fn open(self: *Setup) !void {
        try self.signIn();
        try self.desk.click(main.child("ledgers").at(0));
    }

    fn toast(self: *Setup) []const u8 {
        const toasts = &self.desk.application.preferences.toasts;
        return toasts.text(toasts.count - 1);
    }
};

test "each screen opened is said once in the log, at debug, those of the gate too" {
    const logger = @import("commons/logger.zig");
    const memory_channel = @import("commons/logger/memory_channel.zig");
    var sink = memory_channel.MemoryChannel.init(gpa);
    defer sink.deinit();
    var setup: Setup = undefined;
    try setup.init(true);
    defer setup.deinit();
    setup.desk.application.said_open = "";
    logger.setChannel(sink.channel());
    defer logger.deinit();
    logger.setLevel(.debug);

    try setup.desk.draw();
    try setup.desk.draw();
    try setup.open();
    try setup.desk.draw();
    var said: usize = 0;
    for (0..sink.count()) |index| {
        const at = std.mem.find(u8, sink.line(index), " - screen ") orelse continue;
        const expected = [_][]const u8{ "sign_in", "choose", "home" };
        try expect(said < expected.len);
        const rest = sink.line(index)[at + " - screen ".len ..];
        try expect(std.mem.startsWith(u8, rest, expected[said]));
        said += 1;
    }
    try equal(@as(usize, 3), said);
}

test "the window opens on Entrar, no shell; a wrong password is said, the right one goes to Escolher livro" {
    var setup: Setup = undefined;
    try setup.init(true);
    defer setup.deinit();
    const desk = &setup.desk;
    try expect(desk.rect(sign_in).w > 0);
    try equal(@as(i32, 0), desk.rect(desks.shell).w);
    try desk.check("access_sign_in", canvas.surface());

    const before = desk.rect(sign_in);
    try desk.click(sign_in.child("enter"));
    try strings("Informe o CPF e a senha.", setup.gate.said.text());
    try desk.draw();
    try equal(before, desk.rect(sign_in));
    try setup.type_(sign_in.child("login"), "529982x24725");
    try strings("529.982.247-25", setup.gate.forms.login.slice());
    try setup.type_(sign_in.child("password"), "errada12");
    try desk.key(.enter);
    try strings("CPF ou senha não conferem.", setup.gate.said.text());
    try setup.type_(sign_in.child("login"), "");
    setup.gate.forms.password.clear();
    try setup.type_(sign_in.child("password"), "segredo123");
    try desk.key(.enter);
    try equal(gates.Phase.choose, setup.gate.phase);
    try strings("Bem-vindo, Bruno", setup.toast());
    try equal(@as(usize, 0), setup.gate.forms.password.slice().len);
    try strings("Bruno Araújo", setup.gate.name.text());
    try strings("529.982.247-25", setup.gate.login.text());
}

test "Criar usuário checks its form, creates the user and comes back to Entrar with its CPF" {
    var setup: Setup = undefined;
    try setup.init(true);
    defer setup.deinit();
    const desk = &setup.desk;
    try desk.click(sign_in.child("other").child("create"));
    try equal(gates.Phase.create_user, setup.gate.phase);
    try desk.click(create_user.child("actions").child("create"));
    try strings("Informe um CPF válido.", setup.gate.said.text());
    try setup.type_(create_user.child("login"), "11144477735");
    try setup.type_(create_user.child("name"), "Ana Souza");
    try setup.type_(create_user.child("password"), "segredo123");
    try setup.type_(create_user.child("repeat"), "segredo124");
    try desk.click(create_user.child("actions").child("create"));
    try strings("As duas senhas não são iguais.", setup.gate.said.text());
    try desk.check("access_create_user", canvas.surface());
    setup.gate.forms.repeat.clear();
    try setup.type_(create_user.child("repeat"), "segredo123");
    try desk.key(.enter);
    try equal(gates.Phase.sign_in, setup.gate.phase);
    try strings("111.444.777-35", setup.gate.forms.login.slice());
    try strings("Usuário Ana Souza criado", setup.toast());

    try desk.click(sign_in.child("other").child("create"));
    try desk.click(create_user.child("actions").child("back"));
    try equal(gates.Phase.sign_in, setup.gate.phase);
}

test "while another dracma uses the database, Entrar waits; Tentar de novo takes it once it is free" {
    var setup: Setup = undefined;
    try setup.init(false);
    defer setup.deinit();
    const desk = &setup.desk;
    try expect(setup.gate.busy);
    try desk.check("access_busy", canvas.surface());
    try setup.type_(sign_in.child("login"), "52998224725");
    try setup.type_(sign_in.child("password"), "segredo123");
    try desk.click(sign_in.child("enter"));
    try equal(gates.Phase.sign_in, setup.gate.phase);
    try desk.click(window.child("warnings").child("column").child("busy").child("retry"));
    try expect(setup.gate.busy);
    setup.free = true;
    try desk.click(window.child("warnings").child("column").child("busy").child("retry"));
    try expect(!setup.gate.busy);
    try strings("Banco liberado", setup.toast());
    try equal(@as(i32, 0), desk.rect(window.child("warnings").child("column").child("busy")).w);
}

test "Escolher livro: the invitations answered, a new ledger, and a ledger that opens the shell on Início" {
    var setup: Setup = undefined;
    try setup.init(true);
    defer setup.deinit();
    const desk = &setup.desk;
    try setup.signIn();
    try expect(desk.rect(main.child("invitations")).w > 0);
    try desk.check("access_choose", canvas.surface());

    setup.store.fails = error.NotFound;
    try desk.click(main.child("invitations").at(0).child("accept"));
    try strings("Esse convite não está mais esperando resposta.", setup.gate.said.text());
    setup.store.fails = null;
    try desk.click(main.child("invitations").at(0).child("accept"));
    try strings("Convite aceito: Viagem", setup.toast());
    try desk.click(main.child("invitations").at(0).child("decline"));
    try strings("Convite recusado", setup.toast());
    try desk.click(main.child("new").child("form").child("create"));
    try strings("Informe o nome do livro.", setup.gate.said.text());
    try setup.type_(main.child("new").child("form").child("name"), "casa");
    try desk.key(.enter);
    try strings("Você já tem um livro com esse nome.", setup.gate.said.text());
    setup.gate.forms.ledger.clear();
    try setup.type_(main.child("new").child("form").child("name"), "Viagem");
    try desk.click(main.child("new").child("form").child("create"));
    try strings("Livro Viagem criado", setup.toast());
    try equal(@as(u32, 3), setup.store.writes);

    desk.application.shell.screen = .chart;
    const cards = main.child("ledgers");
    const novel = desk.rect(main.child("new"));
    for (0..2) |index| {
        const card = desk.rect(cards.at(index));
        try equal(novel.x, card.x);
        try equal(novel.w, card.w);
    }
    try expect(desk.rect(cards.at(1)).y > desk.rect(cards.at(0)).y);
    try desk.click(cards.at(0));
    try expect(setup.gate.opened());
    try equal(shells.Screen.home, desk.application.shell.screen);
    try strings("Livro Casa aberto", setup.toast());
    try strings("Livro Casa · Bruno", desk.application.shell.signed.?);

    try desk.click(desks.side.child("brand"));
    try desk.click(window.child("header").child("sign_out"));
    try equal(gates.Phase.sign_in, setup.gate.phase);
}

test "the menu of a session: the brand goes to Escolher livro, Livro e membros at the foot and Sair after Configuração" {
    var setup: Setup = undefined;
    try setup.init(true);
    defer setup.deinit();
    const desk = &setup.desk;
    try setup.open();
    const foot = desks.side.child("foot");
    var y: i32 = 0;
    for ([_][]const u8{ "conflicts", "ledger" }) |name| {
        const where = desk.rect(foot.child(name));
        try expect(where.w > 0 and where.y > y);
        y = where.y;
    }
    const icons = desks.side.child("footer").child("scheme");
    const gear = desk.rect(icons.child("settings"));
    const out = desk.rect(icons.child("sign_out"));
    try expect(gear.w > 0 and gear.y > y and out.y == gear.y and out.x > gear.x and out.right() <= desk.rect(desks.side).right());
    try desk.click(foot.child("ledger"));
    try equal(shells.Screen.ledger, desk.application.shell.screen);
    try strings("Livro e membros", shells.titles.get(.ledger));
    for ([_][]const u8{ "period", "find", "action" }) |part| try equal(@as(i32, 0), desk.rect(desks.tools.child(part)).w);

    try desk.click(desks.side.child("brand"));
    try equal(gates.Phase.choose, setup.gate.phase);
    try expect(desk.rect(main).w > 0);
    try setup.desk.click(main.child("ledgers").at(0));
    try desk.click(desks.side.child("footer").child("scheme").child("sign_out"));
    try equal(gates.Phase.sign_in, setup.gate.phase);
    try expect(!setup.store.signed);
    try strings("Sessão de 529.982.247-25 encerrada", setup.toast());
}

test "Livro e membros, as its owner: the name saved, an invitation sent and taken back, a member out, the ledger removed" {
    var setup: Setup = undefined;
    try setup.init(true);
    defer setup.deinit();
    const desk = &setup.desk;
    try setup.open();
    try desk.visit(.ledger);
    try expect(desk.rect(page.child("invite")).w > 0);
    try desk.check("access_ledger", canvas.surface());

    setup.store.fails = error.Denied;
    try desk.click(page.child("ledger").child("form").child("save"));
    try strings("Seu papel neste livro não permite isso.", setup.gate.membership.said_name.text());
    try desk.click(page.child("invite").child("pending").at(0).child("actions").child("revoke"));
    try strings("Seu papel neste livro não permite isso.", setup.gate.membership.said_invite.text());
    try desk.click(page.child("members").at(1).child("actions").child("remove"));
    try desk.click(uis.Id.root.child("confirm").child("card").child("actions").child("confirm"));
    try strings("Seu papel neste livro não permite isso.", setup.gate.membership.said_confirm.text());
    try desk.key(.escape);
    setup.store.fails = null;

    setup.gate.membership.name.clear();
    try setup.type_(page.child("ledger").child("form").child("name"), "Lar");
    try desk.click(page.child("ledger").child("form").child("save"));
    try strings("Nome do livro salvo", setup.toast());
    try strings("Lar", setup.gate.ledger.?.name.text());

    try desk.click(page.child("invite").child("form").child("send"));
    try strings("Informe o CPF de quem você convida.", setup.gate.membership.said_invite.text());
    try setup.type_(page.child("invite").child("form").child("login"), "390.533.447-05");
    try desk.click(page.child("invite").child("form").child("role").child("list"));
    try desk.write("edi");
    try desk.key(.enter);
    try equal(@as(?@import("domain/access/access.zig").Role, .editor), setup.gate.membership.role);
    try desk.click(page.child("invite").child("form").child("send"));
    try strings("Convite enviado para ***.533.447-**", setup.toast());
    try desk.click(page.child("invite").child("pending").at(0).child("actions").child("revoke"));
    try strings("Convite para ***.444.777-** cancelado", setup.toast());

    try desk.click(page.child("members").at(1).child("actions").child("remove"));
    const asked = uis.Id.root.child("confirm").child("card");
    try desk.click(asked.child("actions").child("confirm"));
    try strings("Membro tirado do livro", setup.toast());

    setup.gate.membership.offset = 10_000;
    try desk.draw();
    try desk.draw();
    try desk.click(page.child("delete").child("ask"));
    const dialog = uis.Id.root.child("confirm").child("card");
    try expect(desk.rect(dialog).w > 0);
    try desk.check("access_delete", canvas.surface());
    try desk.click(dialog.child("actions").child("confirm"));
    try strings("O nome digitado não é o do livro.", setup.gate.membership.said_confirm.text());
    try setup.type_(dialog.child("typed"), "Lar");
    try desk.click(dialog.child("actions").child("confirm"));
    try strings("Livro apagado", setup.toast());
    try equal(gates.Phase.choose, setup.gate.phase);
}

test "a member that is not the owner sees no Convidar, and leaves the ledger" {
    var setup: Setup = undefined;
    try setup.init(true);
    defer setup.deinit();
    const desk = &setup.desk;
    try setup.open();
    setup.gate.ledger.?.role = .reader;
    setup.gate.lists.stale = true;
    try desk.visit(.ledger);
    try equal(@as(i32, 0), desk.rect(page.child("invite")).w);
    try equal(@as(i32, 0), desk.rect(page.child("ledger").child("form").child("save")).w);
    try setup.type_(page.child("ledger").child("form").child("name"), "x");
    try strings("Casa", setup.gate.membership.name.slice());
    try equal(@as(i32, 0), desk.rect(page.child("members").at(1).child("actions").child("remove")).w);
    try desk.click(page.child("members").at(0).child("actions").child("leave"));
    const dialog = uis.Id.root.child("confirm").child("card");
    try desk.click(dialog.child("actions").child("cancel"));
    try equal(@as(i32, 0), desk.rect(dialog).w);
    try desk.click(page.child("members").at(0).child("actions").child("leave"));
    setup.store.fails = error.NotFound;
    try desk.click(dialog.child("actions").child("confirm"));
    try strings("Essa pessoa não é mais membro do livro.", setup.gate.membership.said_confirm.text());
    setup.store.fails = null;
    try desk.click(dialog.child("actions").child("confirm"));
    try strings("Você saiu do livro", setup.toast());
    try equal(gates.Phase.choose, setup.gate.phase);
}

test "lists that cannot be read are said, on Escolher livro and on Livro e membros; without the messages, their keys" {
    var setup: Setup = undefined;
    try setup.init(true);
    defer setup.deinit();
    const desk = &setup.desk;
    try setup.open();
    setup.store.fail_lists = true;
    setup.gate.lists.stale = true;
    try desk.visit(.ledger);
    try expect(setup.gate.lists.failed);
    try expect(desk.rect(page.child("said")).w > 0);
    try desk.click(desks.side.child("brand"));
    try expect(desk.rect(main.child("said")).w > 0);
    try equal(@as(usize, 0), setup.gate.lists.ledgers.len);

    desk.application.catalog = null;
    try desk.click(main.child("new").child("form").child("create"));
    try strings("storage.unavailable", setup.gate.said.text());
}

test "an editor is told what it may do; with no ledger, the screen and its dialog show nothing" {
    var setup: Setup = undefined;
    try setup.init(true);
    defer setup.deinit();
    const desk = &setup.desk;
    try setup.open();
    setup.gate.ledger.?.role = .editor;
    try desk.visit(.ledger);
    try expect(desk.rect(page.child("ledger").child("form").child("save")).w > 0);
    setup.gate.membership.confirm = .delete;
    setup.gate.ledger = null;
    try desk.draw();
    try equal(@as(i32, 0), desk.rect(page).w);
    try equal(@as(i32, 0), desk.rect(uis.Id.root.child("confirm")).w);
    try strings("Livro  · Bruno", try setup.gate.brand(setup.desk.keep.allocator()));
}

test "without a session, Livro e membros shows nothing; a notice too long is cut" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.ledger);
    try equal(@as(i32, 0), desk.rect(page).w);
    const here: gates.Here = .{
        .ui = &desk.application.ui,
        .theme = &desk.application.theme,
        .scratch = desk.keep.allocator(),
        .catalog = null,
        .toasts = &desk.application.preferences.toasts,
        .now = 0,
    };
    here.tell("{s}", .{"xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx"});
    try equal(@as(usize, 120), desk.application.preferences.toasts.text(desk.application.preferences.toasts.count - 1).len);
}

test "the data of the Java come on the first sign in, as a ledger of the user" {
    var setup: Setup = undefined;
    try setup.init(true);
    defer setup.deinit();
    setup.store.legacy = true;
    try setup.signIn();
    try strings("Dados do Dracma Java importados no livro Dracma Java", setup.toast());
}

test "in the standalone mode the book is the ledger open: read when it opens, closed when it is left" {
    const ledgers = @import("../../application/memory_ledgers.zig");
    var store: ledgers.MemoryLedgers = .{};
    var setup: Setup = undefined;
    try setup.init(true);
    defer setup.deinit();
    const desk = &setup.desk;
    desk.application.book.?.close();
    desk.application.book = null;
    desk.application.library = .{ .gpa = gpa, .io = std.testing.io, .store = store.store() };
    try setup.open();
    try equal(@as(u32, 1), store.loads);
    try expect(std.mem.eql(u8, &memory.casa, &desk.application.book.?.ledger().id));
    try desk.click(desks.side.child("brand"));
    try expect(desk.application.book == null);

    store.unreadable = error.NoDatabase;
    try desk.click(main.child("ledgers").at(0));
    try equal(gates.Phase.choose, setup.gate.phase);
    try expect(desk.application.book == null);
    try strings("Não foi possível abrir o livro no banco de dados.", setup.toast());
}

/// The app of a session whose book is the ledger open at the gate, in `store`.
fn librarian(setup: *Setup, store: *@import("../../application/memory_ledgers.zig").MemoryLedgers) !void {
    try setup.init(true);
    const application = &setup.desk.application;
    application.book.?.close();
    application.book = null;
    application.library = .{ .gpa = gpa, .io = std.testing.io, .store = store.store() };
    try setup.open();
}

test "nothing the screens kept of a ledger passes to the next one, nor to who enters after Sair" {
    const samples = @import("infrastructure/ui/shell/sample.zig");
    var store: @import("../../application/memory_ledgers.zig").MemoryLedgers = .{};
    var setup: Setup = undefined;
    try librarian(&setup, &store);
    defer setup.deinit();
    const desk = &setup.desk;
    const application = &desk.application;
    try samples.fill(&application.book.?, desk.keep.allocator(), application.today);
    for ([_]shells.Screen{ .evolution, .statement, .projects }) |each| {
        application.shell.screen = each;
        try desk.draw();
    }
    const kept = &application.screens;
    try expect(kept.evolution.report.held != null and kept.statement.report.held != null);
    try expect(kept.projects.list.held != null and kept.projects.chosen != null);
    try kept.importing.path.set("/home/bruno/extrato.pdf");

    try desk.click(desks.side.child("footer").child("scheme").child("sign_out"));
    try equal(gates.Phase.sign_in, setup.gate.phase);
    try expect(application.book == null);
    try expect(kept.evolution.report.held == null and kept.statement.report.held == null);
    try expect(kept.projects.list.held == null and kept.projects.chosen == null);
    try equal(@as(usize, 0), kept.importing.path.slice().len);
}

test "a session that ended on the server goes back to Entrar, which says so" {
    const actions = @import("infrastructure/ui/shell/actions.zig");
    var store: @import("../../application/memory_ledgers.zig").MemoryLedgers = .{};
    var setup: Setup = undefined;
    try librarian(&setup, &store);
    defer setup.deinit();
    const desk = &setup.desk;
    store.fails = error.Expired;
    store.unreadable = error.Expired;
    const refused = try actions.saveGroup(&desk.application.book.?, desk.keep.allocator(), @splat(40), "Casa");
    try strings("access.session.expired", refused.?.key);
    try desk.draw();
    try equal(gates.Phase.sign_in, setup.gate.phase);
    try expect(desk.application.book == null);
    try strings("A sessão terminou. Entre de novo.", setup.gate.said.text());

    // Ended before a ledger was chosen: the same.
    try desk.draw();
    try setup.type_(sign_in.child("password"), "segredo123");
    try desk.click(sign_in.child("enter"));
    try equal(gates.Phase.choose, setup.gate.phase);
    try desk.click(main.child("ledgers").at(0));
    try equal(gates.Phase.sign_in, setup.gate.phase);
    try strings("A sessão terminou. Entre de novo.", setup.gate.said.text());
}

test "a session that ended while the ledgers are chosen goes back to Entrar too" {
    var store: @import("../../application/memory_ledgers.zig").MemoryLedgers = .{};
    var setup: Setup = undefined;
    try librarian(&setup, &store);
    defer setup.deinit();
    setup.store.fail_lists = true;
    setup.store.list_error = error.Expired;
    setup.gate.choose();
    try setup.desk.draw();
    try setup.desk.draw();
    try equal(gates.Phase.sign_in, setup.gate.phase);
    try strings("A sessão terminou. Entre de novo.", setup.gate.said.text());
    try expect(!setup.gate.lists.expired);
}

test "a CPF corrected in the middle keeps the caret where it was" {
    var setup: Setup = undefined;
    try setup.init(true);
    defer setup.deinit();
    const login = &setup.gate.forms.login;
    try setup.type_(sign_in.child("login"), "52998224725");
    login.moveTo(5, false);
    try setup.desk.key(.backspace);
    try strings("529.822.472-5", login.slice());
    try equal(@as(usize, 3), login.cursor);
    try setup.desk.write("9");
    try strings("529.982.247-25", login.slice());
    try equal(@as(usize, 5), login.cursor);
}

test "Sair leaves nothing of who left: the search, the period and what was typed" {
    var store: @import("../../application/memory_ledgers.zig").MemoryLedgers = .{};
    var setup: Setup = undefined;
    try librarian(&setup, &store);
    defer setup.deinit();
    const desk = &setup.desk;
    const shell = &desk.application.shell;
    try shell.search.set("farmácia");
    shell.period = .{ .year = 2020, .month = 2 };
    try setup.gate.forms.new_name.set("Bruno");
    try setup.gate.forms.ledger.set("Viagem");
    try setup.gate.membership.login.set("111");
    try desk.click(desks.side.child("footer").child("scheme").child("sign_out"));
    try equal(@as(usize, 0), shell.search.slice().len);
    try equal(desk.application.today.year, shell.period.year);
    const forms = &setup.gate.forms;
    for ([_][]const u8{ forms.login.slice(), forms.new_name.slice(), forms.ledger.slice(), setup.gate.membership.login.slice() }) |kept| {
        try equal(@as(usize, 0), kept.len);
    }
}

test "a session that ended is known by what the forms are answered, and goes back to Entrar" {
    var store: @import("../../application/memory_ledgers.zig").MemoryLedgers = .{};
    var setup: Setup = undefined;
    try librarian(&setup, &store);
    defer setup.deinit();
    const desk = &setup.desk;
    const over = "A sessão terminou. Entre de novo.";
    const card = uis.Id.root.child("confirm").child("card");
    try desk.visit(.ledger);
    setup.store.fails = error.Expired;
    try desk.click(page.child("ledger").child("form").child("save"));
    try equal(gates.Phase.sign_in, setup.gate.phase);
    try strings(over, setup.gate.said.text());

    setup.store.fails = null;
    try setup.type_(sign_in.child("password"), "segredo123");
    try desk.click(sign_in.child("enter"));
    try desk.click(main.child("ledgers").at(0));
    try desk.visit(.ledger);
    try desk.click(page.child("members").at(1).child("actions").child("remove"));
    setup.store.fails = error.Expired;
    try desk.click(card.child("actions").child("confirm"));
    try equal(gates.Phase.sign_in, setup.gate.phase);

    setup.store.fails = null;
    try setup.type_(sign_in.child("password"), "segredo123");
    try desk.click(sign_in.child("enter"));
    setup.store.fails = error.Expired;
    try setup.type_(main.child("new").child("form").child("name"), "Viagem");
    try desk.click(main.child("new").child("form").child("create"));
    try equal(gates.Phase.sign_in, setup.gate.phase);

    setup.store.fails = null;
    try setup.type_(sign_in.child("password"), "segredo123");
    try desk.click(sign_in.child("enter"));
    setup.store.fails = error.Expired;
    try desk.click(main.child("invitations").at(0).child("accept"));
    try equal(gates.Phase.sign_in, setup.gate.phase);
    try strings(over, setup.gate.said.text());
}

test "in the client mode, Criar usuário asks for the code and sends it" {
    var setup: Setup = undefined;
    try setup.init(true);
    defer setup.deinit();
    const desk = &setup.desk;
    setup.gate.phase = .create_user;
    setup.gate.facade.code_required = true;
    try desk.draw();
    try setup.type_(create_user.child("login"), "11144477735");
    try setup.type_(create_user.child("code"), "K7QM-4XPD");
    try setup.type_(create_user.child("name"), "Ana Souza");
    try setup.type_(create_user.child("password"), "segredo123");
    try setup.type_(create_user.child("repeat"), "segredo123");
    try desk.click(create_user.child("actions").child("create"));
    try strings("", setup.gate.said.text());
    try equal(gates.Phase.sign_in, setup.gate.phase);
    try equal(@as(usize, 0), setup.gate.forms.new_code.slice().len);
}
