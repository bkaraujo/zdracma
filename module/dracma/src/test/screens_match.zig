//! The web client and the desktop show the same screens: the same book, on the same server, read by the desktop as its
//! client mode does and by a browser, and the texts of each screen compared, one by one and as many times as each shows.
//! What differs today is declared in `known`: a new difference fails, and so does a declared one that is gone.
//!
//! Compared: what is written (titles, labels, buttons, columns, values, what is typed or asked for in a field), not the
//! order, the sizes, the colours or the icons. Part of `zig build test-web` (the `web` job of the CI).
const std = @import("std");
const Allocator = std.mem.Allocator;
const gpa = std.testing.allocator;
const io = std.testing.io;

const desks = @import("infrastructure/ui/support/desk.zig");
const Desk = desks.Desk;
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const web = @import("web.zig");

/// A screen, or one of its states, where the two differ today: what only the web writes and what only the desktop does.
/// Declaring one here is a decision of the owner (`docs/decisoes/interface.md`).
const Known = struct { place: []const u8, only_web: []const []const u8 = &.{}, only_desk: []const []const u8 = &.{} };

const known = [_]Known{
    // The badge of an inactive account and the name of the bank type.
    .{ .place = "chart", .only_web = &.{ "Banco", "Banco", "inativa" }, .only_desk = &.{ "Conta bancária", "Conta bancária", "Inativa" } },
    .{ .place = "chart, Nova conta", .only_web = &.{ "Banco", "Banco", "inativa" }, .only_desk = &.{ "Conta bancária", "Conta bancária", "Inativa" } },
    // Sobre says where the book is and who computes; the desktop says the same in the client mode, where its book is on
    // the server too.
    .{ .place = "settings, Sobre", .only_web = &.{
        "O livro fica no servidor do Dracma; este navegador guarda só a sessão e a configuração dos avisos.",
        "Todo valor tem duas casas decimais; os cálculos são feitos no servidor.",
    }, .only_desk = &.{
        "O livro fica neste computador, em $XDG_DATA_HOME/dracma (ou ~/.local/share/dracma).",
        "Todo valor tem duas casas decimais; datas pelo calendário do computador (UTC).",
    } },
};

/// The texts of the page that show, one a line, as they show (the capitals of the style sheet included).
const page_script =
    \\const out = [];
    \\const shows = (el) => el.getClientRects().length > 0 && getComputedStyle(el).visibility !== "hidden";
    \\const walk = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
    \\for (let node; (node = walk.nextNode());) {
    \\    const el = node.parentElement, raw = node.textContent.trim();
    \\    if (!raw || el.closest("script, style, option, .toasts") || !shows(el)) continue;
    \\    out.push(getComputedStyle(el).textTransform === "uppercase" ? raw.toLocaleUpperCase("pt-BR") : raw);
    \\}
    \\for (const field of document.querySelectorAll("input, textarea")) {
    \\    if (!shows(field) || ["checkbox", "radio", "file", "hidden", "password"].includes(field.type)) continue;
    \\    const text = field.value || field.placeholder;
    \\    if (text) out.push(text);
    \\}
    \\return out.join("\n");
;

/// The day both sides take as today: the one of the desktop of the tests (`support/desk.zig`).
const today_script =
    \\const Real = Date;
    \\window.Date = class extends Real { constructor(...given) { if (given.length) super(...given); else super(2026, 11, 15); } };
;

/// Large enough for the desktop to draw every row and column: what is out of sight is not drawn.
const whole = [2]i32{ 3000, 3000 };

const Match = struct {
    setup: *web.Setup,
    desk: *Desk,
    arena: std.heap.ArenaAllocator,
    /// The places that differ from what is declared.
    failed: usize = 0,

    /// The texts of the frame, sorted.
    fn desktop(self: *Match) ![][]const u8 {
        const a = self.arena.allocator();
        self.desk.application.preferences.toasts.count = 0;
        try self.desk.draw();
        try self.desk.draw();
        const ui = &self.desk.application.ui;
        var found: std.ArrayList([]const u8) = .empty;
        for (ui.marks.items) |mark| {
            if (mark.visible.w <= 0 or mark.visible.h <= 0) continue;
            var at = mark.first;
            while (at != uis.none) {
                const painted = ui.paints.items[at];
                at = painted.next;
                if (painted.paint != .text) continue;
                const text = std.mem.trim(u8, painted.paint.text.text, " ");
                if (text.len > 0) try found.append(a, try a.dupe(u8, text));
            }
        }
        std.mem.sort([]const u8, found.items, {}, before);
        return found.items;
    }

    fn browser(self: *Match) ![][]const u8 {
        const a = self.arena.allocator();
        const all = try self.setup.browser.text(a, page_script, .{});
        var found: std.ArrayList([]const u8) = .empty;
        var lines = std.mem.tokenizeScalar(u8, all, '\n');
        while (lines.next()) |line| try found.append(a, line);
        std.mem.sort([]const u8, found.items, {}, before);
        return found.items;
    }

    /// Compares `place` as both show it, waiting for the answers the page is still to get.
    fn check(self: *Match, place: []const u8) !void {
        const desk = try self.desktop();
        var declared: Known = .{ .place = place };
        for (known) |entry| {
            if (std.mem.eql(u8, entry.place, place)) declared = entry;
        }
        var only_web: []const []const u8 = &.{};
        var only_desk: []const []const u8 = &.{};
        for (0..100) |_| {
            only_web, only_desk = try apart(self.arena.allocator(), try self.browser(), desk);
            if (equal(only_web, declared.only_web) and equal(only_desk, declared.only_desk)) return;
            std.Io.sleep(io, .fromMilliseconds(50), .awake) catch {};
        }
        self.failed += 1;
        std.debug.print("\n{s}: the web and the desktop differ\n", .{place});
        for (only_web) |text| std.debug.print("  only the web:     {s}\n", .{text});
        for (only_desk) |text| std.debug.print("  only the desktop: {s}\n", .{text});
        std.debug.print("  declared as known: {d} on the web, {d} on the desktop\n", .{ declared.only_web.len, declared.only_desk.len });
    }
};

fn before(_: void, a: []const u8, b: []const u8) bool {
    return std.mem.lessThan(u8, a, b);
}

/// What each of two sorted lists has that the other does not, a repeated text as many times as it is over.
fn apart(a: Allocator, left: []const []const u8, right: []const []const u8) !struct { []const []const u8, []const []const u8 } {
    var only_left: std.ArrayList([]const u8) = .empty;
    var only_right: std.ArrayList([]const u8) = .empty;
    var l: usize = 0;
    var r: usize = 0;
    while (l < left.len or r < right.len) {
        const order: std.math.Order = if (l == left.len) .gt else if (r == right.len) .lt else std.mem.order(u8, left[l], right[r]);
        switch (order) {
            .eq => {
                l += 1;
                r += 1;
            },
            .lt => {
                try only_left.append(a, left[l]);
                l += 1;
            },
            .gt => {
                try only_right.append(a, right[r]);
                r += 1;
            },
        }
    }
    return .{ only_left.items, only_right.items };
}

fn equal(a: []const []const u8, b: []const []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |x, y| {
        if (!std.mem.eql(u8, x, y)) return false;
    }
    return true;
}

/// Where the desktop's reports are computed: by the server, as in the client mode, or on the device, as in the standalone.
const Reports = enum { server, device };

fn compare(reports_of: Reports) !void {
    var setup: web.Setup = undefined;
    try setup.init();
    defer setup.deinit();
    try setup.seed();
    const b = &setup.browser;

    // The desktop, composed as `client_mode.zig` does, without queues: each call is made at once.
    var http = @import("commons/protocol/http.zig").Client.init(gpa, io, .{ .host = "127.0.0.1", .port = setup.served.server.port() });
    defer http.deinit();
    const remotes = @import("infrastructure/http/client/remote.zig");
    var remote: remotes.Remote = .{ .gpa = gpa, .transport = remotes.transportOf(&http) };
    defer remote.deinit();
    var access: @import("infrastructure/http/client/remote_access_facade.zig").RemoteAccessFacade = .{ .remote = &remote };
    defer access.deinit();
    var ledgers: @import("infrastructure/http/client/remote_ledger_store.zig").RemoteLedgerStore = .{ .remote = &remote };
    defer ledgers.deinit();
    var reports: @import("infrastructure/http/client/remote_report_facade.zig").RemoteReportFacade = .{ .remote = &remote };

    var desk: Desk = undefined;
    try desk.init(false);
    defer desk.deinit();

    const gates = @import("infrastructure/ui/screens/access/gate.zig");
    var gate: gates.Gate = .init(gpa, access.facade());
    defer gate.deinit();
    desk.size = whole;
    const messages = @import("infrastructure/config/message_files.zig");
    desk.application.catalog = try messages.load(desk.keep.allocator(), io, "application.yaml");
    // What Configuração shows before anything was saved.
    try desk.application.preferences.load(null, desk.keep.allocator());
    desk.application.gate = &gate;
    const admins = @import("infrastructure/ui/screens/admin/admin.zig");
    var admin: @import("infrastructure/http/client/remote_admin_facade.zig").RemoteAdminFacade = .{ .remote = &remote };
    var administering: admins.Administration = .init(gpa, admin.facade());
    defer administering.deinit();
    desk.application.administration = &administering;
    setup.served.api.routes.admins = &@import("infrastructure/http/api.zig").Api.admins;
    desk.application.library = .{ .gpa = gpa, .io = io, .store = ledgers.store(), .reports = if (reports_of == .server) reports.facade() else null };

    var match: Match = .{ .setup = &setup, .desk = &desk, .arena = .init(gpa) };
    defer match.arena.deinit();
    const a = match.arena.allocator();

    const window = uis.Id.root.child("access");
    const sign_in = window.child("column").child("sign_in");
    const create_user = window.child("column").child("create_user");
    try b.onEveryPage(today_script);
    try b.go("/");
    try desk.draw();
    try match.check("Entrar");
    try b.click("[data-action=create]");
    try desk.click(sign_in.child("other").child("create"));
    try match.check("Criar usuário");
    try b.click("[data-action=back]");
    try desk.click(create_user.child("actions").child("back"));

    try setup.signIn();
    try desk.click(sign_in.child("login").child("field"));
    try desk.write("52998224725");
    try desk.click(sign_in.child("password").child("field"));
    try desk.write("segredo123");
    try desk.click(sign_in.child("enter"));
    try match.check("Escolha um livro");

    try b.click("[data-ledger=Casa]");
    try b.waitText(".bar .title", "Início");
    try desk.click(window.child("scroll").child("inner").child("ledgers").at(0));

    const shells = @import("infrastructure/ui/shell/shell.zig");
    const Screen = shells.Screen;
    // Every screen of the menu, and Início again; the dialog of its action, where it has one.
    const screens = [_]struct { Screen, ?[]const u8, ?[]const u8 }{
        .{ .home, null, null },
        .{ .evolution, null, null },
        .{ .net_worth, null, null },
        .{ .chart, "Nova conta", "account" },
        .{ .projects, "Novo projeto", "project" },
        .{ .budget, null, null },
        .{ .statement, "Lançar", "entry" },
        .{ .installments, null, null },
        .{ .importing, null, null },
        .{ .conflicts, null, null },
        .{ .ledger, null, null },
        .{ .settings, null, null },
    };
    for (screens) |item| {
        const screen, const action, const dialog = item;
        const name = @tagName(screen);
        try desk.visit(screen);
        if (shells.groupOf(screen)) |group| {
            const open = "if (!document.querySelector('[data-nav=' + arguments[0] + ']')) " ++
                "document.querySelector('[data-group-head=' + arguments[1] + ']').click(); return '';";
            _ = try b.text(a, open, .{ name, @tagName(group) });
        }
        try b.click(try std.fmt.allocPrint(a, "[data-nav={s}]", .{name}));
        try b.wait(try std.fmt.allocPrint(a, "document.querySelector('#content').dataset.screen === '{s}'", .{name}));
        try match.check(name);
        if (screen == .importing) try prefixes(&match);
        const label = action orelse continue;
        try desk.click(desks.tools.child("action"));
        try b.wait("document.querySelector('[data-action=screen_action]:not([disabled])')");
        try b.click("[data-action=screen_action]");
        try b.wait("document.querySelector('.dialog')");
        try match.check(try std.fmt.allocPrint(a, "{s}, {s}", .{ name, label }));
        try desk.key(.escape);
        _ = try b.text(a, "document.querySelector('.dialog').dispatchEvent(new KeyboardEvent('keydown', {key: 'Escape', bubbles: true})); return '';", .{});
        try b.wait(try std.fmt.allocPrint(a, "!document.querySelector('.dialog') /* {s} */", .{dialog.?}));
    }
    // The other tab of Configuração.
    try desk.click(desks.content.child("tabs").at(1));
    try b.click("[data-tab='1']");
    try match.check("settings, Sobre");

    try administration(&match);
    try std.testing.expectEqual(@as(usize, 0), match.failed);
}

/// The other tab of Importação, with no prefix and with one, and its dialogs.
fn prefixes(match: *Match) !void {
    const b = &match.setup.browser;
    const desk = match.desk;
    const panel = desks.content.child("prefixes");
    const form = uis.Id.root.child("prefix").child("card");
    const escape = "document.querySelector('.dialog').dispatchEvent(new KeyboardEvent('keydown', {key: 'Escape', bubbles: true})); return '';";
    try b.click("[data-tab='1']");
    try desk.click(desks.content.child("tabs").at(1));
    try match.check("importing, Prefixos vazio");
    try b.click("[data-action=new_prefix]");
    try desk.click(panel.child("tools").child("new"));
    try match.check("importing, Novo prefixo");
    try b.fill(".dialog input[name=prefix]", "posto");
    try b.click(".dialog [data-action=confirm]");
    try desk.click(form.child("prefix").child("field"));
    try desk.write("posto");
    try desk.click(form.child("actions").child("save"));
    try match.check("importing, prefixo sem o que preencher");
    try b.fill(".dialog input[name=note]", "Carro");
    try b.click(".dialog [data-action=confirm]");
    try b.waitSelector("[data-prefix=POSTO]");
    try desk.key(.escape);
    // The desktop reads the ledger again, with what the browser wrote.
    try desk.application.book.?.reload();
    // Its notice comes in a frame before the one compared, which drops the notices.
    try desk.draw();
    try match.check("importing, Prefixos");
    try b.click("[data-prefix=POSTO] [data-action=delete]");
    try desk.click(panel.child("table").child("rows").child("rows").at(0).at(5).child("delete"));
    try match.check("importing, Excluir prefixo");
    try desk.key(.escape);
    _ = try b.text(match.arena.allocator(), escape, .{});
    try b.wait("!document.querySelector('.dialog')");
}

/// Manutenção of Administração, its dialog, and the last recalculation. Saúde is left out: what it measures changes from one reading to the next.
fn administration(match: *Match) !void {
    const b = &match.setup.browser;
    const desk = match.desk;
    const page = desks.content.child("screen").child("inner");
    try b.click("[data-nav=admin]");
    try b.waitText(".dialog h2", "Confirme sua senha");
    try b.fill(".dialog input[name=password]", "segredo123");
    try b.click(".dialog [data-action=confirm]");
    try b.waitSelector("[data-banner]");
    try b.click("[role=tab][data-tab='1']");
    // The session of the desktop is another one: its mode is entered apart.
    try desk.visit(.admin);
    try desk.click(uis.Id.root.child("sudo").child("card").child("password").child("field"));
    try desk.write("segredo123");
    try desk.key(.enter);
    try desk.click(page.child("tabs").at(1));
    try match.check("admin, Manutenção");

    try b.click("[data-action=recount]");
    try b.waitSelector(".dialog");
    try desk.click(page.child("totals").child("run"));
    try match.check("admin, Recalcular totalizadores");
    try b.click(".dialog [data-action=confirm]");
    try b.waitSelector("[data-total=last]");
    try desk.click(uis.Id.root.child("recount").child("card").child("actions").child("confirm"));
    try match.check("admin, Último recálculo");
}

test "the web and the desktop write the same on every screen, the desktop's reports computed by the server" {
    try compare(.server);
}

test "the web and the desktop write the same on every screen, the desktop's reports computed on the device" {
    try compare(.device);
}
