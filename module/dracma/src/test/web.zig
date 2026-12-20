//! The web client in a browser, against the server over memory (`MemoryBackend`: Bruno, password `segredo123`, owns Casa
//! where Ana edits). Not in `all.zig`: it needs a WebDriver (`zig build test-web`, and the `web` job of the CI).
//! `DRACMA_WEBDRIVER` (`host:port` of chromedriver) turns it on.
//!
//! The navigation is the prototype's ("Protótipo Dracma desktop"), the same as the desktop's `navigation_test.zig`: these
//! tests do not change after the prototype is approved; when the navigation has to change, the prototype changes first.
const std = @import("std");
const gpa = std.testing.allocator;
const io = std.testing.io;
const equalText = std.testing.expectEqualStrings;

const Browser = @import("infrastructure/http/browser.zig").Browser;
const Api = @import("infrastructure/http/api.zig").Api;

/// The server of the tests, listening on a port of its own, with the files of the web client built in.
const Served = struct {
    pool: @import("commons/concurrency/thread_pool.zig").ThreadPool,
    reactor: @import("commons/concurrency/reactor.zig").Reactor,
    api: Api,
    files: @import("commons/web/static_files.zig").StaticFiles,
    filters: [2]@import("commons/protocol/http/server.zig").Filter,
    server: @import("commons/protocol/http/server.zig").Server,

    /// Made in place: the server points at it.
    fn start(self: *Served) !void {
        const thread_pool = @import("commons/concurrency/thread_pool.zig");
        const reactors = @import("commons/concurrency/reactor.zig");
        self.pool = try thread_pool.ThreadPool.init(gpa, io, .{ .size = 2 });
        try self.pool.start();
        self.reactor = try reactors.Reactor.init(gpa, io, &self.pool, .{ .slots = 64 });
        try self.reactor.start();
        try self.api.init();
        self.files = @import("infrastructure/http/server/web_client.zig").of(null);
        self.filters = .{ self.files.filter(), self.api.guard.filter() };
        try self.listen(0);
    }

    fn listen(self: *Served, port: u16) !void {
        const servers = @import("commons/protocol/http/server.zig");
        self.server = servers.Server.init(gpa, io, .{ .handler = self.api.dispatcher.handler(), .filters = &self.filters });
        try self.server.start(port, &self.reactor);
    }

    fn stop(self: *Served) void {
        self.server.stop();
        self.api.deinit();
        self.reactor.deinit();
        self.pool.deinit();
    }
};

/// The server and a browser on it, signed out.
const Setup = struct {
    served: Served,
    browser: Browser,

    fn init(self: *Setup) !void {
        const driver = std.testing.environ.getAlloc(gpa, "DRACMA_WEBDRIVER") catch return error.SkipZigTest;
        defer gpa.free(driver);
        try self.served.start();
        errdefer self.served.stop();
        self.browser = try Browser.open(gpa, io, driver, self.served.server.port());
    }

    fn deinit(self: *Setup) void {
        self.browser.close();
        self.served.stop();
    }

    /// Entrar as Bruno: Escolher livro.
    fn signIn(self: *Setup) !void {
        const b = &self.browser;
        try b.go("/");
        try b.fill("[data-form=sign_in] input[name=login]", "bruno");
        try b.fill("[data-form=sign_in] input[name=password]", "segredo123");
        try b.click("[data-action=enter]");
        try b.wait("document.querySelector('#content').dataset.screen === 'choose' && document.querySelector('[data-ledger]')");
    }

    /// Opens Casa: Início, in the shell.
    fn open(self: *Setup) !void {
        try self.signIn();
        try self.browser.click("[data-ledger=Casa]");
        try self.browser.waitText(".bar .title", "Início");
    }
};

/// The groups of the menu, top to bottom, each with its screens and their names as the prototype has them; then its
/// foot. One group is open at a time (a sanfona).
const groups = [_]struct { []const u8, []const u8, []const struct { []const u8, []const u8 } }{
    .{ "reports", "Relatórios", &.{ .{ "home", "Início" }, .{ "evolution", "Evolução" }, .{ "net_worth", "Patrimônio" } } },
    .{ "records", "Cadastro", &.{ .{ "chart", "Plano de contas" }, .{ "projects", "Projetos" }, .{ "budget", "Orçamento" } } },
    .{ "entries", "Lançamentos", &.{ .{ "statement", "Extrato" }, .{ "installments", "Parcelamentos" }, .{ "importing", "Importação" } } },
};
const foot = "Conflitos|Livro e membros|Configuração|Sair|Sobre|Componentes";

/// The tools of each screen: period, search and action.
const tools = [_]struct { []const u8, []const u8, bool, ?[]const u8 }{
    .{ "home", "none", false, null },
    .{ "statement", "month", true, "Lançar" },
    .{ "installments", "month", true, null },
    .{ "budget", "year", true, null },
    .{ "projects", "none", false, "Novo projeto" },
    .{ "evolution", "year", true, null },
    .{ "net_worth", "year", true, null },
    .{ "importing", "none", true, null },
    .{ "chart", "none", true, "Nova conta" },
    .{ "conflicts", "none", true, null },
    .{ "settings", "none", false, null },
    .{ "about", "none", false, null },
    .{ "gallery", "none", false, null },
};

const groups_script =
    \\return [...document.querySelectorAll(".menu .group")].map((group) => group.dataset.group + "=" +
    \\    group.querySelector(".group-head").firstChild.textContent + ":" +
    \\    [...group.querySelectorAll(".nav-item")].map((item) => item.textContent).join(",")).join(";");
;

/// The menu as `groups_script` writes it, with only `open` showing its screens.
fn menuWith(a: std.mem.Allocator, open: ?[]const u8) ![]const u8 {
    var parts: std.ArrayList(u8) = .empty;
    for (groups, 0..) |group, index| {
        if (index > 0) try parts.append(a, ';');
        try parts.print(a, "{s}={s}:", .{ group[0], group[1] });
        if (open == null or !std.mem.eql(u8, open.?, group[0])) continue;
        for (group[2], 0..) |screen, at| try parts.print(a, "{s}{s}", .{ if (at > 0) "," else "", screen[1] });
    }
    return parts.items;
}

test "Entrar: a wrong password is said on the form; the right one opens Escolher livro and says welcome" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    try b.go("/extrato");
    try b.waitText("[data-form=sign_in] h1", "Entrar");
    try b.fill("[data-form=sign_in] input[name=login]", "bruno");
    try b.fill("[data-form=sign_in] input[name=password]", "errada123");
    try b.click("[data-action=enter]");
    try b.waitText("[data-form=sign_in] .said", "Usuário ou senha não conferem.");
    try b.fill("[data-form=sign_in] input[name=password]", "segredo123");
    try b.waitText("[data-form=sign_in] .said", "");
    try b.click("[data-action=enter]");
    try b.waitText(".chooser h1", "Escolha um livro");
    try b.waitText(".toast .text", "Bem-vindo, Bruno");
    try equalText("/livros", try b.text(arena.allocator(), "return location.pathname;", .{}));
    try equalText("Bruno Araújo (bruno)", try b.text(arena.allocator(), "return document.querySelector('[data-who]').textContent;", .{}));
}

test "Criar usuário: what the server refuses is said on the form; Voltar goes back to Entrar" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    try b.go("/");
    try b.click("[data-action=create]");
    try b.waitText("[data-form=create_user] h1", "Criar usuário");
    try b.fill("[data-form=create_user] input[name=login]", "Maria!");
    try b.click("[data-form=create_user] [data-action=create]");
    try b.waitText("[data-form=create_user] .said", "O usuário deve ter letras minúsculas, números e _, começando por letra.");
    try b.click("[data-action=back]");
    try b.waitText("[data-form=sign_in] h1", "Entrar");
}

test "Escolher livro: the invitation, the ledgers as cards, Novo livro refused without a name; a card opens Início" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    try setup.signIn();
    try b.waitText("[data-section=invitations] [data-invitation] span", "Ana convidou você para o livro Viagem, como editor.");
    const cards = "return [...document.querySelectorAll('[data-ledger]')].map((card) => card.innerText.replace(/\\s+/g, ' ')).join('|');";
    try equalText("Casa Dono 2 membros Abrir|Reforma Editor 1 membro Abrir", try b.text(arena.allocator(), cards, .{}));
    try b.click("[data-section=new] [data-action=create]");
    try b.waitText("[data-section=new] .said", "Informe o nome do livro.");
    try b.click("[data-ledger=Casa]");
    try b.waitText(".bar .title", "Início");
    try b.waitText(".toast:last-child .text", "Livro Casa aberto");
    try equalText("/inicio", try b.text(arena.allocator(), "return location.pathname;", .{}));
    try equalText("Livro Casa · Bruno", try b.text(arena.allocator(), "return document.querySelector('[data-signed]').textContent;", .{}));
}

test "the menu: its groups in the prototype's order, each with its screens and their names, one open at a time" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try setup.open();
    try equalText(try menuWith(a, "reports"), try b.text(a, groups_script, .{}));
    try b.click("[data-group-head=records]");
    try equalText(try menuWith(a, "records"), try b.text(a, groups_script, .{}));
    try b.click("[data-group-head=records]");
    try equalText(try menuWith(a, null), try b.text(a, groups_script, .{}));
    const feet = "return [...document.querySelectorAll('.foot .nav-item')].map((item) => item.textContent).join('|');";
    try equalText(foot, try b.text(a, feet, .{}));
}

test "each item of the menu opens its screen, its group open; the top bar has only its name" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try setup.open();
    for (groups) |group| {
        for (group[2]) |item| {
            const head = try std.fmt.allocPrint(a, "[data-group-head={s}]", .{group[0]});
            if (!std.mem.eql(u8, try b.text(a, "return document.querySelector(arguments[0]).getAttribute('aria-expanded');", .{head}), "true")) {
                try b.click(head);
            }
            try b.click(try std.fmt.allocPrint(a, ".menu [data-nav={s}]", .{item[0]}));
            try b.waitText(".bar .title", item[1]);
            try equalText(try menuWith(a, group[0]), try b.text(a, groups_script, .{}));
            try equalText(item[1], try b.text(a, "return document.querySelector('.bar').textContent.trim();", .{}));
        }
    }
}

test "the tools of each screen, at the top of its content" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try setup.open();
    const script =
        \\const row = document.querySelector(".content > .tools");
        \\if (!row) return "none";
        \\if (row !== document.querySelector(".content").firstElementChild) return "not first";
        \\const period = row.querySelector("[data-period]")?.dataset.period ?? "none";
        \\const search = row.querySelector("input[name=search]") ? "search" : "-";
        \\const action = row.querySelector("[data-action=screen_action]")?.textContent ?? "-";
        \\return [period, search, action].join(" ");
    ;
    const paths = "return Object.fromEntries(Object.entries(Shell.screens).map(([name, spec]) => [name, spec.path]));";
    const found = try b.run(a, paths, .{});
    for (tools) |tool| {
        try b.go(found.object.get(tool[0]).?.string);
        try b.wait("document.querySelector('.bar .title')");
        const expected = if (std.mem.eql(u8, tool[1], "none") and !tool[2] and tool[3] == null)
            "none"
        else
            try std.fmt.allocPrint(a, "{s} {s} {s}", .{ tool[1], if (tool[2]) "search" else "-", tool[3] orelse "-" });
        errdefer std.debug.print("screen {s}\n", .{tool[0]});
        try equalText(expected, try b.text(a, script, .{}));
    }
}

test "Alt+Up and Alt+Down go through the screens of the menu, in its order, opening their groups; none past its ends" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try setup.open();
    try b.press("", "ArrowUp", true);
    try b.waitText(".bar .title", "Início");
    for (groups) |group| {
        for (group[2]) |item| {
            if (std.mem.eql(u8, item[0], "home")) continue;
            try b.press("", "ArrowDown", true);
            try b.waitText(".bar .title", item[1]);
            try equalText(try menuWith(a, group[0]), try b.text(a, groups_script, .{}));
        }
    }
    try b.press("", "ArrowDown", true);
    try b.waitText(".bar .title", "Importação");
    try b.press("", "ArrowUp", true);
    try b.waitText(".bar .title", "Parcelamentos");
    try b.click(".foot [data-nav=settings]");
    try b.waitText(".bar .title", "Configuração");
    try b.press("", "ArrowUp", true);
    try b.waitText(".bar .title", "Configuração");
}

test "the period moves by month or year, with Alt+Left and Alt+Right too" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try setup.open();
    try b.go("/extrato");
    const shown = "return document.querySelector('.period .shown').textContent;";
    const now = try b.text(a, shown, .{});
    try b.click("[data-action=next]");
    try b.press("", "ArrowLeft", true);
    try equalText(now, try b.text(a, shown, .{}));
    try b.go("/orcamento");
    const year = try b.text(a, shown, .{});
    try b.click("[data-action=previous]");
    const before = try std.fmt.allocPrint(a, "{d}", .{try std.fmt.parseInt(u32, year, 10) - 1});
    try equalText(before, try b.text(a, shown, .{}));
}

test "Livro e membros: the members, the role picked from a list that filters while typed, an invitation sent" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try setup.open();
    try b.click(".foot [data-nav=ledger]");
    try b.waitText(".bar .title", "Livro e membros");
    try b.waitSelector("[data-member=ana]");
    const members = "return [...document.querySelectorAll('[data-section=members] .line')].map((line) => line.innerText.replace(/\\s+/g, ' ').trim()).join('|');";
    try equalText("Bruno Araújo (você) bruno Dono|Ana Souza ana Editor Tirar do livro", try b.text(a, members, .{}));
    try b.waitText("[data-pending=ana] span:nth-child(3)", "19/12/2026");

    try b.fill("[data-combo=role] input", "lei");
    const options = "return [...document.querySelectorAll('[data-combo=role] .options:not(.hidden) > *')].map((one) => one.textContent).join('|');";
    try equalText("Leitor", try b.text(a, options, .{}));
    try b.fill("[data-combo=role] input", "x");
    try equalText("Nenhum papel com esse nome.", try b.text(a, options, .{}));
    try b.fill("[data-combo=role] input", "edi");
    try b.press("[data-combo=role] input", "Enter", false);
    try equalText("Editor", try b.text(a, "return document.querySelector('[data-combo=role] input').value;", .{}));

    try b.fill("[data-section=invite] input[name=login]", "carla");
    try b.click("[data-action=send]");
    try b.waitText(".toast:last-child .text", "Convite enviado para carla");
    try std.testing.expectEqual(.editor, setup.served.api.memory.store.last_role.?);
}

test "Apagar livro: the dialog asks the name; Cancelar and Escape close it" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    try setup.open();
    try b.click(".foot [data-nav=ledger]");
    try b.click("[data-section=delete] [data-action=ask]");
    try b.waitText(".dialog h2", "Apagar o livro Casa?");
    try b.click(".dialog [data-action=cancel]");
    try b.wait("!document.querySelector('.dialog')");
    try b.click("[data-section=delete] [data-action=ask]");
    try b.press("", "Escape", false);
    try b.wait("!document.querySelector('.dialog')");
    try b.click("[data-section=delete] [data-action=ask]");
    try b.fill(".dialog input[name=typed]", "Outro");
    try b.click(".dialog [data-action=confirm]");
    try b.waitText(".dialog .said", "O nome digitado não é o do livro.");
}

test "Sair closes the session: Entrar again, with its toast" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    try setup.open();
    try b.click(".foot [data-action=sign_out]");
    try b.waitText("[data-form=sign_in] h1", "Entrar");
    try b.waitText(".toast:last-child .text", "Sessão de bruno encerrada");
}

test "the server out of reach: Entrar says so, and Tentar de novo finds it again" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    try b.go("/");
    const port = setup.served.server.port();
    setup.served.server.stop();
    try b.fill("[data-form=sign_in] input[name=login]", "bruno");
    try b.fill("[data-form=sign_in] input[name=password]", "segredo123");
    try b.click("[data-action=enter]");
    try b.wait("!document.querySelector('[data-panel=offline]').classList.contains('hidden')");
    try b.waitText("[data-panel=offline] .strong", "Servidor fora do ar");
    try setup.served.listen(port);
    try b.click("[data-panel=offline] [data-action=retry]");
    try b.wait("document.querySelector('[data-panel=offline]').classList.contains('hidden')");
    try b.waitText(".toast:last-child .text", "Conectado ao servidor");
}

test "values and percentages with 2 places" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    try b.go("/");
    const script =
        \\return [Money.format(123456), Money.format(-5), Money.format(0), Money.format(100000000000n), Money.percent(0.495),
        \\    Money.percent(1), Money.element(-1250).className, Money.element(1250, {signed: true}).textContent].join(" ");
    ;
    try equalText("1.234,56 -0,05 0,00 1.000.000.000,00 49,50% 100,00% money neg +12,50", try b.text(arena.allocator(), script, .{}));
}

test "the toast: at the position, as many at once and for the time Configuração keeps" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try b.go("/");
    try equalText("toasts pos-6 3", try b.text(a, "Toast.show('a'); const s = document.querySelector('.toasts'); return s.className + ' ' + Toast.setting('TOAST_LIMIT');", .{}));
    const script =
        \\localStorage.setItem("dracma.settings.TOAST_POSITION", "1");
        \\localStorage.setItem("dracma.settings.TOAST_LIMIT", "2");
        \\localStorage.setItem("dracma.settings.DURATION_TOAST", "1");
        \\["b", "c", "d"].forEach((text) => Toast.show(text));
        \\const stack = document.querySelector(".toasts");
        \\return stack.className + " " + [...stack.querySelectorAll(".toast .text")].map((one) => one.textContent).join(",");
    ;
    try equalText("toasts pos-1 c,d", try b.text(a, script, .{}));
    try b.wait("document.querySelectorAll('.toast').length === 0");
    try equalText("6", try b.text(a, "localStorage.setItem('dracma.settings.TOAST_POSITION', '9'); return String(Toast.setting('TOAST_POSITION'));", .{}));
}

test "the codec of the browser reads the bytes of the server and writes them again the same, and the server reads its own" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try b.go("/");
    const protobuf = @import("commons/protobuf.zig");
    const wire = @import("infrastructure/http/wire/ledger_wire.zig");
    const leg: wire.Leg = .{ .id = @splat(9), .account = @splat(8), .direction = .outgoing, .amount = 12_345, .installment = 2, .due = -40, .realized = false, .memo = "ç" };
    const state: wire.State = .{ .version = std.math.maxInt(u64), .payloads = &.{
        .{ .change = .{ .transaction_written = .{ .id = @splat(7), .written = 1 << 60, .name = "Mercado", .date = 20_500, .installments = 3, .legs = &.{leg} } } },
        .{ .change = .{ .ledger_created = .{ .roots = &.{ @as([16]u8, @splat(1)), @as([16]u8, @splat(2)) } } } },
        .{ .change = .{ .project_archived = .{ .project = @splat(3), .on = 0 } } },
        .{},
    } };
    var bytes: std.Io.Writer.Allocating = .init(a);
    try protobuf.encode(&bytes.writer, state);
    const hex = try std.fmt.allocPrint(a, "{x}", .{bytes.written()});
    const script =
        \\const bytes = Uint8Array.from(arguments[0].match(/../g), (pair) => parseInt(pair, 16));
        \\const state = Protobuf.decode("ledger.State", bytes);
        \\const again = Array.from(Protobuf.encode("ledger.State", state), (byte) => byte.toString(16).padStart(2, "0")).join("");
        \\const written = state.payloads[0].change.transaction_written;
        \\return [again, String(state.version), written.name, String(written.written), written.legs[0].direction, written.legs[0].due,
        \\    written.legs[0].memo, state.payloads[2].change.project_archived.on, String(state.payloads[3].change)].join(" ");
    ;
    const expected = try std.fmt.allocPrint(a, "{s} 18446744073709551615 Mercado 1152921504606846976 outgoing -40 ç 0 null", .{hex});
    try equalText(expected, try b.text(a, script, .{hex}));

    const written =
        \\const change = Protobuf.encode("ledger.Change", {version: 3, payloads: [{change: {group_saved: {id: Protobuf.idBytes("05050505-0505-0505-0505-050505050505"), name: "Casa"}}}]});
        \\return Array.from(change, (byte) => byte.toString(16).padStart(2, "0")).join("");
    ;
    const from_browser = try b.text(a, written, .{});
    const raw = try a.alloc(u8, from_browser.len / 2);
    _ = try std.fmt.hexToBytes(raw, from_browser);
    const change = try protobuf.decode(wire.Change, a, raw, .{});
    try std.testing.expectEqual(3, change.version);
    try equalText("Casa", change.payloads[0].change.?.group_saved.name);
    try std.testing.expectEqual(@as([16]u8, @splat(5)), change.payloads[0].change.?.group_saved.id);
}
