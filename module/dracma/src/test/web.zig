//! The web client in a browser, against the server over memory (`MemoryBackend`: Bruno, password `segredo123`, owns Casa
//! where Ana edits). Not in `all.zig`: it needs a WebDriver (`zig build test-web`, and the `web` job of the CI).
//! `DRACMA_WEBDRIVER` (`host:port` of chromedriver) turns it on.
//!
//! The navigation is the prototype's ("Protótipo Dracma desktop"), the same as the desktop's `navigation_test.zig`: these
//! tests do not change after the prototype is approved; when the navigation has to change, the prototype changes first.
const std = @import("std");
const equalText = std.testing.expectEqualStrings;
const gpa = std.testing.allocator;
const io = std.testing.io;

const Api = @import("infrastructure/http/api.zig").Api;
const Browser = @import("infrastructure/http/browser.zig").Browser;

/// The server of the tests, listening on a port of its own, with the files of the web client built in.
pub const Served = struct {
    pool: @import("commons/concurrency.zig").ThreadPool,
    reactor: @import("commons/concurrency.zig").Reactor,
    api: Api,
    files: @import("commons/web.zig").filter.StaticFiles,
    filters: [2]@import("commons/protocol/http.zig").Filter,
    server: @import("commons/protocol/http.zig").Server,

    /// Made in place: the server points at it.
    fn start(self: *Served) !void {
        const concurrency = @import("commons/concurrency.zig");
        self.pool = try concurrency.ThreadPool.init(gpa, io, .{ .size = 2 });
        try self.pool.start();
        self.reactor = try concurrency.Reactor.init(gpa, io, &self.pool, .{ .slots = 64 });
        try self.reactor.start();
        try self.api.init();
        // Nobody is an administrator but where a test says so: the menu of the others stays the prototype's.
        self.api.routes.admins = &.{};
        // The tests load the page again at will; the one of the pause says how long it is.
        self.api.open.setReloadPause(0);
        self.files = @import("infrastructure/http/server/web_client.zig").of(null);
        self.filters = .{ self.files.filter(), self.api.guard.filter() };
        try self.listen(0);
    }

    fn listen(self: *Served, port: u16) !void {
        const http = @import("commons/protocol/http.zig");
        self.server = http.Server.init(gpa, io, .{ .handler = self.api.dispatcher.handler(), .filters = &self.filters });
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
pub const Setup = struct {
    served: Served,
    browser: Browser,

    pub fn init(self: *Setup) !void {
        const driver = std.testing.environ.getAlloc(gpa, "DRACMA_WEBDRIVER") catch return error.SkipZigTest;
        defer gpa.free(driver);
        try self.served.start();
        errdefer self.served.stop();
        self.browser = try Browser.open(gpa, io, driver, self.served.server.port());
    }

    pub fn deinit(self: *Setup) void {
        self.browser.close();
        self.served.stop();
    }

    /// Entrar as Bruno: Escolher livro.
    pub fn signIn(self: *Setup) !void {
        const b = &self.browser;
        try b.go("/");
        try b.fill("[data-form=sign_in] input[name=login]", "52998224725");
        try b.fill("[data-form=sign_in] input[name=password]", "segredo123");
        try b.click("[data-action=enter]");
        try b.wait("document.querySelector('#content').dataset.screen === 'choose' && document.querySelector('[data-ledger]')");
    }

    /// Writes in Casa what the screens of the entries show (`screens_fixture.zig`), as Bruno.
    pub fn seed(self: *Setup) !void {
        const api = &self.served.api;
        try @import("infrastructure/http/screens_fixture.zig").seed(api, try self.session());
    }

    /// A session of Bruno over the API, apart from the one of the browser.
    fn session(self: *Setup) ![]const u8 {
        const api = &self.served.api;
        const sessions = @import("infrastructure/http/server/sessions.zig");
        const memory = @import("application/memory_access.zig");
        const opened = try api.open.open(.of(memory.bruno, .{ .login = "bruno", .name = "Bruno" }, sessions.nowMs(api.open.io)));
        return api.allocator().dupe(u8, &opened);
    }

    /// Writes in Casa a bank of the third level, Ativo › Bancos › Inter: those of `seed` are of the second.
    fn seedBank(self: *Setup) !void {
        const api = &self.served.api;
        const memory = @import("application/memory_access.zig");
        const fixture = @import("infrastructure/http/screens_fixture.zig");
        const wire = @import("infrastructure/http/wire/ledger_wire.zig");
        const payloads = [_]wire.Payload{
            fixture.account(@splat(71), "Bancos", .asset, fixture.asset),
            fixture.account(@splat(72), "Inter", .bank, @splat(71)),
        };
        const changes = try api.route("/ledgers/{s}/changes", memory.casa);
        const kept = try api.call(.post, changes, try self.session(), try api.encoded(wire.Change{ .version = api.memory.version, .payloads = &payloads }));
        if (kept.status != .ok) return error.NotSeeded;
    }

    /// Moves the period of the screen shown to `month` of `year`, by its buttons.
    pub fn month(self: *Setup, a: std.mem.Allocator, year: u32, number: u32, name: []const u8) !void {
        const b = &self.browser;
        const script =
            \\const names = ["janeiro", "fevereiro", "março", "abril", "maio", "junho", "julho", "agosto", "setembro", "outubro",
            \\    "novembro", "dezembro"];
            \\const [shown, year] = document.querySelector(".period .shown").textContent.split(" de ");
            \\return String(arguments[0] - (Number(year) * 12 + names.indexOf(shown)));
        ;
        const steps = try std.fmt.parseInt(i32, try b.text(a, script, .{year * 12 + number - 1}), 10);
        for (0..@abs(steps)) |_| try b.click(if (steps > 0) "[data-action=next]" else "[data-action=previous]");
        try b.waitText(".period .shown", try std.fmt.allocPrint(a, "{s} de {d}", .{ name, year }));
    }

    /// Moves the period of the screen shown, by year, to `year`, by its buttons.
    pub fn toYear(self: *Setup, a: std.mem.Allocator, number: u32) !void {
        const b = &self.browser;
        const script = "return String(arguments[0] - Number(document.querySelector('.period .shown').textContent));";
        const steps = try std.fmt.parseInt(i32, try b.text(a, script, .{number}), 10);
        for (0..@abs(steps)) |_| try b.click(if (steps > 0) "[data-action=next]" else "[data-action=previous]");
        try b.waitText(".period .shown", try std.fmt.allocPrint(a, "{d}", .{number}));
    }

    /// Opens Casa: Início, in the shell.
    pub fn open(self: *Setup) !void {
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
const foot = "Conflitos|Livro e membros";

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
    try b.fill("[data-form=sign_in] input[name=login]", "52998224725");
    try b.fill("[data-form=sign_in] input[name=password]", "errada123");
    try b.click("[data-action=enter]");
    try b.waitText("[data-form=sign_in] .said", "CPF ou senha não conferem.");
    try b.fill("[data-form=sign_in] input[name=password]", "segredo123");
    try b.waitText("[data-form=sign_in] .said", "");
    try b.click("[data-action=enter]");
    try b.waitText(".chooser h1", "Escolha um livro");
    try b.waitText(".toast .text", "Bem-vindo, Bruno");
    try equalText("choose", try b.text(arena.allocator(), "return document.querySelector('#content').dataset.screen;", .{}));
    try equalText("/", try b.text(arena.allocator(), "return location.pathname;", .{}));
    try equalText("Bruno Araújo (529.982.247-25)", try b.text(arena.allocator(), "return document.querySelector('[data-who]').textContent;", .{}));
}

test "Criar usuário: what the server refuses is said on the form; Voltar goes back to Entrar" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    try b.go("/");
    try b.click("[data-action=create]");
    try b.waitText("[data-form=create_user] h1", "Criar usuário");
    try b.fill("[data-form=create_user] input[name=login]", "Maria!529.982.247-2");
    try b.wait("document.querySelector('[data-form=create_user] input[name=login]').value === '529.982.247-2'");
    try b.click("[data-form=create_user] [data-action=create]");
    try b.waitText("[data-form=create_user] .said", "Informe um CPF válido.");
    try b.fill("[data-form=create_user] input[name=login]", "11144477735");
    try b.fill("[data-form=create_user] input[name=name]", "Ana");
    try b.fill("[data-form=create_user] input[name=password]", "segredo123");
    try b.fill("[data-form=create_user] input[name=repeat]", "segredo123");
    try b.click("[data-form=create_user] [data-action=create]");
    try b.waitText("[data-form=create_user] .said", "Informe o código de cadastro.");
    setup.served.api.codeFor("11144477735");
    try b.fill("[data-form=create_user] input[name=code]", Api.code);
    try b.click("[data-form=create_user] [data-action=create]");
    try b.waitText("[data-form=sign_in] h1", "Entrar");
    try b.click("[data-action=create]");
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
    const as_wide = "const side = (e) => { const r = e.getBoundingClientRect(); return [r.x, r.width].map(Math.round).join(','); }; " ++
        "const novel = side(document.querySelector('[data-section=new]')); " ++
        "return String([...document.querySelectorAll('[data-ledger]')].every((card) => side(card) === novel));";
    try equalText("true", try b.text(arena.allocator(), as_wide, .{}));
    try b.click("[data-section=new] [data-action=create]");
    try b.waitText("[data-section=new] .said", "Informe o nome do livro.");
    try b.click("[data-ledger=Casa]");
    try b.waitText(".bar .title", "Início");
    try b.waitText(".toast:last-child .text", "Livro Casa aberto");
    try equalText("home", try b.text(arena.allocator(), "return document.querySelector('#content').dataset.screen;", .{}));
    try equalText("/", try b.text(arena.allocator(), "return location.pathname;", .{}));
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
    // Configuração and Sair are icons beside the theme, named by their titles.
    const icons = "return [...document.querySelectorAll('.footer [data-nav=settings], .footer [data-action=sign_out]')].map((item) => item.title).join('|');";
    try equalText("Configuração|Sair", try b.text(a, icons, .{}));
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
    try b.click(".footer [data-nav=settings]");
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
    try b.waitSelector("[data-member=\"***.444.777-**\"]");
    const members = "return [...document.querySelectorAll('[data-section=members] .line')].map((line) => line.innerText.replace(/\\s+/g, ' ').trim()).join('|');";
    try equalText("Bruno Araújo (você) 529.982.247-25 Dono|Ana Souza ***.444.777-** Editor Tirar do livro", try b.text(a, members, .{}));
    try b.waitText("[data-pending=\"***.444.777-**\"] span:nth-child(3)", "19/12/2026");

    try b.fill("[data-combo=role] input", "lei");
    const options = "return [...document.querySelectorAll('[data-combo=role] .options:not(.hidden) > *')].map((one) => one.textContent).join('|');";
    try equalText("Leitor", try b.text(a, options, .{}));
    try b.fill("[data-combo=role] input", "x");
    try equalText("Nenhum papel com esse nome.", try b.text(a, options, .{}));
    try b.fill("[data-combo=role] input", "edi");
    try b.press("[data-combo=role] input", "Enter", false);
    try equalText("Editor", try b.text(a, "return document.querySelector('[data-combo=role] input').value;", .{}));

    try b.fill("[data-section=invite] input[name=login]", "39053344705");
    try b.click("[data-action=send]");
    try b.waitText(".toast:last-child .text", "Convite enviado para ***.533.447-**");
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
    try b.click(".footer [data-action=sign_out]");
    try b.waitText("[data-form=sign_in] h1", "Entrar");
    try b.waitText(".toast:last-child .text", "Sessão de 529.982.247-25 encerrada");
}

test "the server out of reach: Entrar says so, and Tentar de novo finds it again" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    try b.go("/");
    const port = setup.served.server.port();
    setup.served.server.stop();
    try b.fill("[data-form=sign_in] input[name=login]", "52998224725");
    try b.fill("[data-form=sign_in] input[name=password]", "segredo123");
    try b.click("[data-action=enter]");
    try b.wait("!document.querySelector('[data-panel=offline]').classList.contains('hidden')");
    try b.waitText("[data-panel=offline] .strong", "Servidor fora do ar");
    try setup.served.listen(port);
    try b.click("[data-panel=offline] [data-action=retry]");
    try b.wait("document.querySelector('[data-panel=offline]').classList.contains('hidden')");
    try b.waitText(".toast:last-child .text", "Conectado ao servidor");
}

test "each screen opened is said once in the console, at debug, by its name" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const b = &setup.browser;
    try setup.signIn();
    _ = try b.run(a, "window.said = []; console.debug = (line) => window.said.push(line); return null;", .{});
    try b.click("[data-ledger=Casa]");
    try b.waitText(".bar .title", "Início");
    _ = try b.run(a, "App.render(); App.go('/extrato'); App.render(); return null;", .{});
    try b.waitText(".bar .title", "Extrato");
    const said = "return window.said.map((line) => line.replace(/ in \\d+ us$/, '')).join('|');";
    try equalText("screen home opened|screen statement opened", try b.text(a, said, .{}));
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

test "changing the theme at the foot of the menu says it, by a toast" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    try setup.open();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const click = "document.querySelector('.scheme [data-scheme=dark]').click(); return document.documentElement.dataset.scheme;";
    try equalText("dark", try b.text(arena.allocator(), click, .{}));
    try b.waitText(".toast:last-child .text", "Tema alterado");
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
    const line = "const line = getComputedStyle(document.querySelector('.toast'), '::after'); return line.animationName + ' ' + line.animationDuration;";
    try equalText("toast-time 1s", try b.text(a, line, .{}));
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

/// The cells of each row of `selector`, by "|", one row a line.
const rows_script =
    \\return [...document.querySelectorAll(arguments[0])].map((row) => [...row.children]
    \\    .map((cell) => (cell.querySelector(".branch > .cut") ?? cell).innerText.replace(/\s+/g, " ").trim()).join("|")).join("\n");
;

test "Extrato: the figures, the accounts by group and the lines of the month, as the server computes them" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try setup.seed();
    try setup.open();
    try b.go("/extrato");
    try setup.month(a, 2026, 12, "dezembro");
    try b.waitText("[data-figure=closing] .value", "6.287,50");
    const figures = "return [...document.querySelectorAll('[data-figure] .value')].map((one) => one.textContent).join('|');";
    try equalText("0,00|+ 8.000,00|− 1.712,50|6.287,50", try b.text(a, figures, .{}));
    const accounts =
        \\return [...document.querySelectorAll(".accounts fieldset")].map((group) => group.querySelector("legend").textContent + ":" +
        \\    [...group.querySelectorAll(".account")].map((one) => (one.querySelector("input").checked ? "x " : "") + one.textContent).join(",")).join(";");
    ;
    try equalText("Banco:Carteira,x Nubank;Cartão de crédito:Cartão BTG;Corretora:XP Investimentos", try b.text(a, accounts, .{}));
    const lines = try b.text(a, rows_script, .{".table.statement .line"});
    try equalText(
        \\05/12/2026|Nubank|Despesas › Moradia › Aluguel Aluguel|− 1.500,00|
        \\03/12/2026|Nubank|Ativo › Carteira Saque|− 200,00|
        \\02/12/2026|Nubank|Despesas › Mercado Café|− 12,50|
        \\01/12/2026|Nubank|Receitas › Salário Salário de dezembro|+ 8.000,00|
    , lines);
    try equalText("4 lançamentos em dezembro · mais recentes primeiro", try b.text(a, "return document.querySelector('.statement-main > .foot').textContent;", .{}));
}

test "Extrato: what is counted, the accounts checked and the search change the lines" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try setup.seed();
    try setup.open();
    try b.go("/extrato");
    try setup.month(a, 2026, 12, "dezembro");
    try b.waitSelector("[data-line=Aluguel]");
    try b.click("[data-account=Carteira] input");
    try b.waitSelector("[data-line='Feira do mês']");
    try equalText("03/12/2026|Nubank, Carteira|Ativo › Carteira Saque|+ 0,00|", try b.text(a, rows_script, .{"[data-line=Saque]"}));
    try equalText("Planejado", try b.text(a, "return document.querySelector(\"[data-line='Feira do mês'] .badge\").textContent;", .{}));

    const count = "return String(document.querySelectorAll('.table.statement .line').length);";
    try b.click("[data-show=planned]");
    try b.wait("document.querySelectorAll('.table.statement .line').length === 1");
    try equalText("− 350,40", try b.text(a, "return document.querySelector('[data-figure=decreases] .value').textContent;", .{}));
    try b.click("[data-show=realized]");
    try b.wait("document.querySelectorAll('.table.statement .line').length === 4");
    try b.click("[data-show=both]");
    try b.wait("document.querySelectorAll('.table.statement .line').length === 5");
    try equalText("5", try b.text(a, count, .{}));

    try b.fill("input[name=search]", "padaria");
    try b.wait("document.querySelectorAll('.table.statement .line').length === 1");
    try b.waitSelector("[data-line='Café']");
    try b.fill("input[name=search]", "nada");
    try b.waitText("[data-empty]", "Nenhum lançamento nas contas marcadas.");
    try b.fill("input[name=search]", "");
    try b.wait("document.querySelectorAll('.table.statement .line').length === 5");

    try b.click("[data-account=Carteira] input");
    try b.wait("document.querySelectorAll('.table.statement .line').length === 4");
    try b.click("[data-account=Nubank] input");
    try b.waitText("[data-empty]", "Marque ao menos uma conta para ver o extrato.");
}

test "Lançar: from an account to another, both picked from lists that filter; Excluir asks first" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try setup.seed();
    try setup.seedBank();
    try setup.open();
    try b.go("/extrato");
    try setup.month(a, 2026, 12, "dezembro");
    try b.waitSelector("[data-line=Aluguel]");

    try b.click("[data-action=screen_action]");
    try b.waitText(".dialog .heading", "Novo lançamento");
    try b.click(".dialog [data-action=confirm]");
    try b.waitText(".dialog .said", "Escolha as duas contas na lista.");
    try b.fill(".dialog [data-field=day] input", "10/12/2026");
    try b.fill(".dialog [data-field=amount] input", "219,90");
    try b.fill(".dialog [data-field=description] input", "Conta de luz");
    // The groups over what is found show, but only an account of the third level may be picked.
    try b.fill("[data-combo=from] input", "nub");
    try b.press("[data-combo=from] input", "Enter", false);
    try equalText("nub", try b.text(a, "return document.querySelector('[data-combo=from] input').value;", .{}));
    try b.fill("[data-combo=from] input", "inter");
    const options = "return [...document.querySelectorAll(`[data-combo=${arguments[0]}] .options:not(.hidden) .option`)].map((one) => one.textContent.trim()).join('|');";
    try equalText("Ativo|Bancos|Inter", try b.text(a, options, .{"from"}));
    try b.press("[data-combo=from] input", "Enter", false);
    try b.fill("[data-combo=to] input", "alug");
    try equalText("Despesas|Moradia|Aluguel", try b.text(a, options, .{"to"}));
    try b.press("[data-combo=to] input", "Enter", false);
    try b.click(".dialog [data-action=confirm]");
    try b.waitText(".toast:last-child .text", "Lançamento salvo");
    try b.waitSelector("[data-line='Conta de luz']");
    try equalText("10/12/2026|Inter|Despesas › Moradia › Aluguel Conta de luz|− 219,90|", try b.text(a, rows_script, .{"[data-line='Conta de luz']"}));

    try b.click("[data-line='Conta de luz'] [data-action=delete]");
    try b.waitText(".dialog .heading", "Excluir lançamento");
    const said = "return [...document.querySelectorAll('.dialog .dialog-body p')].slice(0, 2).map((one) => one.textContent).join(' ');";
    try equalText("O lançamento “Conta de luz”, de 10/12/2026, no valor de 219,90,", try b.text(a, said, .{}));
    try b.click(".dialog [data-action=confirm]");
    try b.waitText(".toast:last-child .text", "Lançamento excluído");
    try b.wait("!document.querySelector(\"[data-line='Conta de luz']\")");
}

test "the drawer of an entry: a line opens it; Editar and Salvar change it; Estornar and its undoing" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    try setup.seed();
    try setup.open();
    try b.go("/extrato");
    try setup.month(arena.allocator(), 2026, 12, "dezembro");
    try b.waitSelector("[data-line=Aluguel]");

    try b.click("[data-line=Aluguel] .description");
    try b.waitText("[data-drawer] .heading", "Aluguel");
    try b.waitText("[data-fact=value] .strong", "1.500,00");
    try b.waitText("[data-fact=status] .badge.state.ok", "Realizado");
    try b.click("[data-drawer] [data-action=edit]");
    // The accounts show whole, with a scroll bar, inside the drawer; the groups can't be picked.
    for ([_][]const u8{ "from", "to" }) |side| {
        const script =
            \\const combo = document.querySelector(`[data-drawer] [data-combo=${arguments[0]}]`);
            \\combo.querySelector("input").focus();
            \\const list = combo.querySelector(".options");
            \\const [at, over] = [list.getBoundingClientRect(), document.querySelector(".drawer-scroll").getBoundingClientRect()];
            \\const group = [...list.children].find((one) => one.textContent.trim() === "Moradia");
            \\group.click();
            \\return [list.children.length, list.scrollHeight > list.clientHeight, list.offsetWidth - list.clientWidth > 4, at.width >= 340,
            \\    at.left >= over.left && at.right <= over.right, group.matches(".group"), combo.querySelector(".active").textContent.trim(),
            \\    list.classList.contains("hidden")].join("|");
        ;
        try equalText("13|true|true|true|true|true|Aluguel|false", try b.text(arena.allocator(), script, .{side}));
    }
    try b.waitText("[data-fact=status] [aria-pressed=true]", "Realizado");
    try b.click("[data-fact=status] [data-state=planned]");
    try b.waitText("[data-fact=status] [aria-pressed=true]", "Planejado");
    try b.click("[data-fact=status] [data-state=realized]");
    try b.waitText("[data-fact=status] [aria-pressed=true]", "Realizado");
    try b.fill("[data-drawer] input[name=title]", "Aluguel de dezembro");
    try b.click("[data-drawer] [data-action=save]");
    try b.waitText(".toast:last-child .text", "Lançamento salvo");
    try b.waitText("[data-drawer] .heading", "Aluguel de dezembro");

    try b.click("[data-drawer] [data-action=reverse]");
    try b.waitText(".toast:last-child .text", "Estorno lançado");
    try b.click("[data-undoing='0'] [data-action=undo]");
    try b.waitText(".toast:last-child .text", "Estorno excluído");
    try b.click("[data-drawer] [data-action=close]");
    try b.wait("!document.querySelector('[data-drawer]')");
}

test "the drawer of an entry: one not read is closed; a ledger changed is read again; kept but not read, the edit ends" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try setup.seed();
    try setup.open();
    try b.go("/extrato");
    try setup.month(a, 2026, 12, "dezembro");
    try b.waitSelector("[data-line=Aluguel]");

    _ = try b.text(a, hold_script, .{ "GET", "/transactions/", 403 });
    try b.click("[data-line=Aluguel] .description");
    try b.wait("window.held");
    _ = try b.text(a, release_script, .{});
    try b.wait("document.querySelector('[data-drawer] .said').textContent !== ''");
    try b.click("[data-drawer] [data-action=close]");
    try b.wait("!document.querySelector('[data-drawer]')");

    // Someone else writes in between: refused once, with what was typed still there, and then over what was read again.
    try b.click("[data-line=Aluguel] .description");
    try b.click("[data-drawer] [data-action=edit]");
    try b.fill("[data-drawer] input[name=title]", "Aluguel novo");
    setup.served.api.memory.version += 1;
    try b.click("[data-drawer] [data-action=save]");
    try b.waitText("[data-drawer] .said", "Outra pessoa alterou o livro; ele foi lido de novo.");
    try b.wait("document.querySelector('[data-drawer] input[name=title]')?.value === 'Aluguel novo'");
    // The answer of the reading comes after the words.
    _ = try b.text(a, "setTimeout(() => { window.settled = true; }, 300); return '';", .{});
    try b.wait("window.settled");
    try b.click("[data-drawer] [data-action=save]");
    try b.waitText("[data-drawer] .heading", "Aluguel novo");

    try b.click("[data-drawer] [data-action=edit]");
    try b.fill("[data-drawer] input[name=title]", "Aluguel final");
    // The answer comes without the views, as when the server could not work them out: the drawer is read.
    _ = try b.text(a, unnamed_script, .{});
    _ = try b.text(a, hold_script, .{ "GET", "/transactions/", 403 });
    try b.click("[data-drawer] [data-action=save]");
    try b.wait("window.held");
    _ = try b.text(a, release_script, .{});
    try b.wait("!document.querySelector('[data-drawer] input[name=title]')");
    try b.waitSelector("[data-drawer] [data-action=edit]");
}

const unnamed_script =
    \\const real = window.fetch;
    \\window.fetch = (address, options) => {
    \\    delete options.headers["x-dracma-views"];
    \\    return real(address, options);
    \\};
    \\return "";
;

const count_script =
    \\const real = window.fetch;
    \\window.asked = [];
    \\window.fetch = (address, options) => {
    \\    window.asked.push(options.method);
    \\    return real(address, options);
    \\};
    \\return "";
;

test "a change kept draws the screen and the drawer again with what came in its answer: nothing else is asked" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try setup.seed();
    try setup.open();
    try b.go("/extrato");
    try setup.month(a, 2026, 12, "dezembro");
    try b.click("[data-line=Aluguel] .description");
    try b.click("[data-drawer] [data-action=edit]");
    try b.fill("[data-drawer] input[name=title]", "Aluguel novo");

    _ = try b.text(a, count_script, .{});
    const loads = setup.served.api.memory.loads;
    try b.click("[data-drawer] [data-action=save]");
    try b.waitText("[data-drawer] .heading", "Aluguel novo");
    try b.waitSelector("[data-line='Aluguel novo']");
    _ = try b.text(a, "setTimeout(() => { window.settled = true; }, 300); return '';", .{});
    try b.wait("window.settled");
    try equalText("PUT", try b.text(a, "return window.asked.join();", .{}));
    try std.testing.expectEqual(loads + 1, setup.served.api.memory.loads);

    // Another month is asked for, as ever.
    try b.click("[data-drawer] [data-action=close]");
    try b.wait("!document.querySelector('[data-drawer]')");
    try setup.month(a, 2026, 11, "novembro");
    try b.wait("window.asked.includes('GET')");
}

test "Parcelamentos: the figures, the months ahead and the purchases of the month, as the server computes them" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try setup.seed();
    try setup.open();
    try b.go("/parcelamentos");
    try setup.month(a, 2026, 12, "dezembro");
    try b.waitSelector("[data-purchase=Notebook]");
    const figures = "return [...document.querySelectorAll('[data-figure]')].map((one) => [...one.children].map((part) => part.textContent).join(' ')).join('|');";
    try equalText("Total do mês 525,00|A pagar depois 2.400,00", try b.text(a, figures, .{}));
    const months = "return [...document.querySelectorAll('.bars .column')].map((one) => one.dataset.month).join('|');";
    try equalText("Dez/26|Jan/27|Fev/27|Mar/27|Abr/27|Mai/27|Jun/27|Jul/27|Ago/27", try b.text(a, months, .{}));
    try equalText("Notebook|Cartão BTG|2/10|300,00|2.400,00", try b.text(a, rows_script, .{"[data-purchase=Notebook]"}));
    try equalText("Óculos|Cartão BTG|4/4|225,00|0,00", try b.text(a, rows_script, .{"[data-purchase=Óculos]"}));
    // A purchase opens its drawer.
    try b.click("[data-purchase=Notebook]");
    try b.waitSelector(".drawer-scrim");
    try b.click(".drawer-scrim [data-action=close]");
    try b.wait("!document.querySelector('.drawer-scrim')");

    try b.fill("input[name=search]", "oculos");
    try b.wait("!document.querySelector('[data-purchase=Notebook]') && document.querySelector('[data-purchase=Óculos]')");
    try b.fill("input[name=search]", "");
    try b.waitSelector("[data-purchase=Notebook]");
    try setup.month(a, 2026, 8, "agosto");
    try b.waitText("[data-empty]", "Nenhuma parcela neste mês.");
}

test "Plano de contas: the tree with each account and its type, and the groups that open and close" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try setup.seed();
    try setup.open();
    try b.go("/plano-de-contas");
    try b.waitSelector("[data-row=Nubank]");
    try equalText("Nubank|Banco|", try b.text(a, rows_script, .{"[data-row=Nubank]"}));
    try equalText("Banco Antigo inativa|Banco|", try b.text(a, rows_script, .{"[data-row='Banco Antigo']"}));
    // The groups of the second level start closed; a click on the row of one opens and closes it.
    try b.wait("document.querySelector('[data-row=Salário]') && !document.querySelector('[data-row=Aluguel]')");
    try b.click("[data-row=Moradia]");
    try b.waitSelector("[data-row=Aluguel]");
    try b.click("[data-row=Moradia]");
    try b.wait("!document.querySelector('[data-row=Aluguel]')");
    try b.fill("input[name=search]", "alug");
    try b.wait("document.querySelectorAll('.table.tree .line').length === 3");
    const names = "return [...document.querySelectorAll('.table.tree .line')].map((one) => one.dataset.row).join('|');";
    try equalText("Despesas|Moradia|Aluguel", try b.text(a, names, .{}));
}

test "Plano de contas: Nova conta under a group of its type, inactivating, and deleting with where its entries go" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try setup.seed();
    try setup.open();
    try b.go("/plano-de-contas");
    try b.waitSelector("[data-row=Mercado]");

    try b.click("[data-action=screen_action]");
    try b.waitText(".dialog .heading", "Nova conta");
    try b.fill(".dialog [data-field=name] input", "a");
    try b.fill("[data-combo=parent] input", "desp");
    const options = "return [...document.querySelectorAll('[data-combo=parent] .options:not(.hidden) .option')].map((one) => one.textContent.trim()).join('|');";
    try equalText("Despesas", try b.text(a, options, .{}));
    try b.press("[data-combo=parent] input", "Enter", false);
    try b.click(".dialog [data-action=confirm]");
    try b.waitText(".dialog .said", "Nome deve ter no mínimo 2 caracteres");
    // Typed again, the line empties (docs/LEIAUTE.md).
    try b.fill(".dialog [data-field=name] input", "La");
    try b.waitText(".dialog .said", "");
    try b.fill(".dialog [data-field=name] input", "Lazer");
    try b.click(".dialog [data-action=confirm]");
    try b.waitText(".toast:last-child .text", "Conta criada");
    try b.waitSelector("[data-row=Lazer]");

    try b.click("[data-row=Mercado] [data-action=freeze]");
    try b.waitText(".toast:last-child .text", "Conta inativada");
    try b.waitSelector("[data-row=Mercado].inactive");

    try b.click("[data-row=Mercado] [data-action=delete]");
    try b.waitText(".dialog .heading", "Excluir conta");
    try b.click(".dialog [data-action=confirm]");
    try b.waitText(".dialog .said", "A conta tem 5 lançamentos: escolha para qual conta movê-los");
    try b.fill("[data-combo=rebase] input", "alug");
    try b.press("[data-combo=rebase] input", "Enter", false);
    try b.click(".dialog [data-action=confirm]");
    try b.waitText(".toast:last-child .text", "Conta excluída");
    try b.wait("!document.querySelector('[data-row=Mercado]')");
}

test "Projetos: the projects by group, the one chosen with its figures, groups and items, and the archived ones" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try setup.seed();
    try setup.open();
    try b.go("/projetos");
    try b.waitSelector("[data-chosen='Reforma da cozinha']");
    const heads = "return [...document.querySelectorAll('[data-project-group]')].map((one) => one.textContent).join('|');";
    try equalText("Casa1", try b.text(a, heads, .{}));
    try equalText("Reforma da cozinha 5,00%", try b.text(a, "return document.querySelector(\"[data-project='Reforma da cozinha']\").innerText.replace(/\\s+/g, ' ').trim();", .{}));
    const figures = "return [...document.querySelectorAll('[data-figure]')].map((one) => one.innerText.replace(/\\s+/g, ' ').trim()).join('|');";
    try equalText("Previsto 6.000,00 2 itens|Consumido 300,00 5,00% do previsto|Saldo 5.700,00 1 item com lançamentos", try b.text(a, figures, .{}));
    try equalText(
        \\Mercado|1.000,00|300,00|700,00|30,00%
        \\Moradia|5.000,00|0,00|5.000,00|0,00%
    , try b.text(a, rows_script, .{"[data-spend]"}));
    try equalText(
        \\Armário|Aluguel|5.000,00|0,00|0
        \\Pintura|Mercado|1.000,00|300,00|1
    , try b.text(a, rows_script, .{"[data-item]"}));

    try b.click("[data-project=Viagem]");
    try b.waitSelector("[data-chosen=Viagem]");
    try b.click("[data-archived-head]");
    try b.waitSelector("[data-project=Mudança]");
    try equalText("Mudança Casa · arquivado em 30/11/2026", try b.text(a, "return document.querySelector('[data-project=Mudança]').innerText.replace(/\\s+/g, ' ').trim();", .{}));
    try b.click("[data-project=Mudança]");
    try b.waitSelector("[data-chosen=Mudança] [data-action=reopen]");
    try b.waitSelector("[data-chosen=Mudança] .archived-note");
}

test "Projetos: Novo grupo, Novo projeto in it, Novo item, Arquivar after asking, and Reabrir" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try setup.seed();
    try setup.open();
    try b.go("/projetos");
    try b.waitSelector("[data-chosen='Reforma da cozinha']");

    try b.click("[data-action=new_group]");
    try b.waitText(".dialog .heading", "Novo grupo");
    try b.fill(".dialog [data-field=name] input", "Lazer");
    try b.click(".dialog [data-action=confirm]");
    try b.waitText(".toast:last-child .text", "Grupo salvo");

    try b.click("[data-action=screen_action]");
    try b.waitText(".dialog .heading", "Novo projeto");
    try b.fill(".dialog [data-field=name] input", "Praia");
    try b.click("[data-group-choice=Lazer]");
    try b.click(".dialog [data-action=confirm]");
    try b.waitText(".toast:last-child .text", "Projeto salvo");
    try b.waitSelector("[data-chosen=Praia]");
    try equalText("Grupo Lazer", try b.text(a, "return document.querySelector('[data-chosen=Praia] .caption').textContent;", .{}));

    try b.click("[data-chosen=Praia] [data-action=item]");
    try b.waitText(".dialog .heading", "Novo item");
    try b.fill(".dialog [data-field=description] input", "Hotel");
    try b.fill("[data-combo=category] input", "merc");
    try b.press("[data-combo=category] input", "Enter", false);
    try b.fill(".dialog [data-field=expected] input", "2.000,00");
    try b.click(".dialog [data-action=confirm]");
    try b.waitText(".toast:last-child .text", "Item salvo");
    try b.waitSelector("[data-item=Hotel]");
    try equalText("Hotel|Mercado|2.000,00|0,00|0", try b.text(a, rows_script, .{"[data-item=Hotel]"}));

    try b.click("[data-item=Hotel]");
    try b.waitText(".dialog .heading", "Editar item");
    try b.fill(".dialog [data-field=expected] input", "2.500,00");
    try b.click(".dialog [data-action=confirm]");
    try b.wait("!document.querySelector('.dialog')");
    try b.waitText("[data-item=Hotel] span:nth-child(3)", "2.500,00");

    try b.click("[data-chosen=Praia] [data-action=archive]");
    try b.waitText(".dialog .heading", "Arquivar Praia?");
    try b.click(".dialog [data-action=confirm]");
    try b.waitText(".toast:last-child .text", "Projeto arquivado");
    try b.waitSelector("[data-chosen=Praia] .archived-note");
    try b.click("[data-chosen=Praia] [data-action=reopen]");
    try b.waitText(".toast:last-child .text", "Projeto reaberto");
    try b.waitSelector("[data-chosen=Praia] [data-action=archive]");
}

test "Orçamento: the cards, the groups adding up their accounts, the result, with the realized of the year before copied after asking" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try setup.seed();
    try setup.open();
    try b.go("/orcamento");
    try setup.toYear(a, 2027);
    try b.waitSelector("[data-row=Receitas]");
    try b.waitText("[data-action=copy]", "Copiar realizado de 2026");
    try b.click("[data-action=copy]");
    try b.waitText(".dialog .heading", "Copiar realizado");
    try b.click(".dialog [data-action=confirm]");
    try b.waitText(".toast:last-child .text", "Realizado de 2026 copiado para 2027");
    try b.waitText("[data-row=Salário] .cell:nth-child(13) button", "8.000,00");
    const figures = "return [...document.querySelectorAll('[data-figure]')].map((one) => one.innerText.replace(/\\s+/g, ' ').trim()).join('|');";
    try equalText("Receitas previstas 8.000,00|Despesas previstas 3.312,50|Resultado previsto 4.687,50|Despesas realizadas 2.400,00 72,45% do previsto",
        try b.text(a, figures, .{}));
    try equalText("Receitas|0,00|0,00|0,00|0,00|0,00|0,00|0,00|0,00|0,00|0,00|0,00|8.000,00|8.000,00|8.000,00", try b.text(a, rows_script, .{"[data-row=Receitas]"}));
    try equalText("Despesas|0,00|0,00|0,00|0,00|0,00|0,00|0,00|0,00|225,00|225,00|525,00|2.337,50|3.312,50|3.312,50", try b.text(a, rows_script, .{"[data-row=Despesas]"}));
    try equalText("Moradia|0,00|0,00|0,00|0,00|0,00|0,00|0,00|0,00|0,00|0,00|0,00|1.500,00|1.500,00|1.500,00", try b.text(a, rows_script, .{"[data-row=Moradia]"}));
    try equalText("Mercado|0,00|0,00|0,00|0,00|0,00|0,00|0,00|0,00|225,00|225,00|525,00|837,50|1.812,50|1.812,50", try b.text(a, rows_script, .{"[data-row=Mercado]"}));
    try equalText("Resultado|0,00|0,00|0,00|0,00|0,00|0,00|0,00|0,00|-225,00|-225,00|-525,00|5.662,50|4.687,50|4.687,50", try b.text(a, rows_script, .{"[data-row=Resultado]"}));
    try b.fill("input[name=search]", "alug");
    try b.wait("!document.querySelector('[data-row=Mercado]') && document.querySelector('[data-row=Aluguel]')");
    try equalText("Despesas|Moradia|Aluguel", try b.text(a, "return [...document.querySelectorAll('.table.budget .line:not(.result)')].map((row) => row.dataset.row).join('|');", .{}));
}

test "Orçamento: a month edited in its cell, Tab and Enter move, what is refused is said, Escape gives up; Limpar after asking" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try setup.seed();
    try setup.open();
    try b.go("/orcamento");
    try setup.toYear(a, 2027);
    try b.click("[data-row=Salário] button[aria-label='Salário, janeiro']");
    try b.fill("[data-editing] input[aria-label='Salário, janeiro']", "1.000,00");
    try b.press("[data-editing] input", "Tab", false);
    try b.waitText(".toast:last-child .text", "Orçamento salvo");
    try b.waitSelector("[data-editing] input[aria-label='Salário, fevereiro']");
    try b.fill("[data-editing] input", "abc");
    try b.press("[data-editing] input", "Enter", false);
    try b.waitText(".budget .said", "Valor inválido: use números como 1.234,56.");
    try b.fill("[data-editing] input", "-5");
    try b.press("[data-editing] input", "Enter", false);
    try b.waitText(".budget .said", "O orçamento não aceita valor negativo.");
    try b.waitSelector("[data-editing].refused input[aria-label='Salário, fevereiro']");
    try b.press("[data-editing] input", "Escape", false);
    try b.wait("!document.querySelector('[data-editing]') && document.querySelector('.budget .said').textContent === ''");
    try equalText("Salário|1.000,00|0,00|0,00|0,00|0,00|0,00|0,00|0,00|0,00|0,00|0,00|0,00|1.000,00|8.000,00", try b.text(a, rows_script, .{"[data-row=Salário]"}));
    try equalText("Receitas previstas 1.000,00", try b.text(a, "return document.querySelector('[data-figure=income]').innerText.replace(/\\s+/g, ' ').trim();", .{}));

    // Moradia starts closed: opened, the keys move to its account too.
    try b.click("[data-row=Moradia] .toggle");
    try b.click("[data-row=Mercado] button[aria-label='Mercado, março']");
    try b.fill("[data-editing] input", "1.600");
    try b.press("[data-editing] input", "Enter", false);
    try b.waitText(".toast:last-child .text", "Orçamento salvo");
    try b.waitSelector("[data-editing] input[aria-label='Aluguel, março']");
    try b.click("[data-action=save]");
    try b.waitText("[data-row=Mercado] .cell:nth-child(4) button", "1.600,00");

    try b.click("[data-action=clear]");
    try b.waitText(".dialog .heading", "Limpar orçamento");
    try b.click(".dialog [data-action=cancel]");
    try b.wait("!document.querySelector('.dialog')");
    try b.waitText("[data-row=Salário] .cell:nth-child(2) button", "1.000,00");
    try b.click("[data-action=clear]");
    try b.click(".dialog [data-action=confirm]");
    try b.waitText(".toast:last-child .text", "Orçamento limpo");
    try b.waitText("[data-row=Salário] .cell:nth-child(2) button", "0,00");
}

test "Orçamento: Salvar with the cell being edited hidden by the search leaves its month as it is" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try setup.seed();
    try setup.open();
    try b.go("/orcamento");
    try setup.toYear(a, 2027);
    // Moradia starts closed: opened, Enter goes on to its account.
    try b.click("[data-row=Moradia] .toggle");
    try b.click("[data-row=Mercado] button[aria-label='Mercado, março']");
    try b.fill("[data-editing] input", "1.600");
    try b.press("[data-editing] input", "Enter", false);
    try b.waitText("[data-row=Mercado] .cell:nth-child(4) button", "1.600,00");
    try b.press("[data-editing] input", "Escape", false);
    try b.click("[data-row=Mercado] button[aria-label='Mercado, março']");
    try b.waitSelector("[data-editing] input[aria-label='Mercado, março']");
    try b.fill("input[name=search]", "alug");
    try b.wait("!document.querySelector('[data-row=Mercado]') && document.querySelector('[data-row=Aluguel]')");
    try b.click("[data-action=save]");
    try b.waitText(".toast:last-child .text", "Orçamento salvo");
    try b.go("/orcamento");
    try setup.toYear(a, 2027);
    try b.waitText("[data-row=Mercado] .cell:nth-child(4) button", "1.600,00");
}

test "Início: the money of the accounts in the months up to today, Geral, Entradas or Saídas, the period and the eye" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    try setup.seed();
    try setup.open();
    try b.waitText(".summary > .muted", "Fluxo geral nos últimos 6 meses");
    try b.click("[data-span='12']");
    try b.waitText(".summary > .muted", "Fluxo geral nos últimos 12 meses");
    try b.click("[data-kind=incoming]");
    try b.waitText(".summary > .muted", "Entradas nos últimos 12 meses");
    try b.wait("!document.querySelector('[data-legend=outgoing]') && document.querySelectorAll('.flow-bars .column').length === 12");
    try b.click("[data-kind=outgoing]");
    try b.waitText(".summary > .muted", "Saídas nos últimos 12 meses");
    try b.click("[data-action=eye]");
    try b.waitText("[data-figure=flow]", "R$ ••••••");
    try b.waitText("[data-action=eye]", "Mostrar valores");
}

test "Evolução: Receitas, the accounts under Despesas with their share and tint, the result; the planned counted or not" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try setup.seed();
    try setup.open();
    try b.go("/evolucao");
    try setup.toYear(a, 2026);
    try b.waitSelector("tr[data-row=Mercado]");
    try equalText("Mercado|0,00|0,00|0,00|0,00|0,00|0,00|0,00|0,00|225,00|225,00|525,00|1.187,90|2.162,90|540,73",
        try b.text(a, rows_script, .{"tr[data-row=Mercado]"}));
    try equalText("Receitas|0,00|0,00|0,00|0,00|0,00|0,00|0,00|0,00|0,00|0,00|0,00|8.000,00|8.000,00|2.000,00",
        try b.text(a, rows_script, .{"tr[data-row=Receitas]"}));
    try equalText("Resultado|0,00|0,00|0,00|0,00|0,00|0,00|0,00|0,00|-225,00|-225,00|-525,00|5.312,10|4.337,10|1.084,28",
        try b.text(a, rows_script, .{"tr[data-row=Resultado]"}));
    const heat = "return [...document.querySelectorAll('tr[data-row=Mercado] td')].map((cell) => [...cell.classList].find((name) => name.startsWith('heat')) ?? '-').join('|');";
    try equalText("-|-|-|-|-|-|-|-|heat-low|heat-low|-|heat-high|-|-", try b.text(a, heat, .{}));
    try b.click("[data-action=export]");
    try b.waitText(".toast:last-child .text", "Arquivo exportado");

    try b.click("input[name=planned]");
    try b.wait("document.querySelector('tr[data-row=Mercado] td:nth-child(13)')?.innerText.trim() === '837,50'");
}

test "Evolução: a value opens what it is made of at the right, Fechar closes it; the result has no transactions" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try setup.seed();
    try setup.open();
    try b.go("/evolucao");
    try setup.toYear(a, 2026);
    try b.click("tr[data-row=Mercado] td:nth-child(13) button");
    try b.waitText("aside.detail h2", "Despesas › Mercado");
    try b.waitText("aside.detail > .muted", "Dez/26 · 5 lançamentos · 1.187,90");
    try equalText("5", try b.text(a, "return String(document.querySelectorAll('aside.detail [data-entry]').length);", .{}));
    try b.waitSelector("tr[data-row=Mercado] td.chosen");
    try b.click("aside.detail [data-entry]");
    try b.waitSelector("aside.drawer [data-action=edit]");
    try b.click("aside.drawer [data-action=close]");
    try b.wait("!document.querySelector('aside.drawer')");
    try b.click("aside.detail [data-action=close]");
    try b.wait("!document.querySelector('aside.detail')");
    try b.click("tr[data-row=Resultado] td:nth-child(14) button");
    try b.waitText("aside.detail h2", "Resultado");
    try b.waitText("aside.detail .empty", "O resultado é a diferença entre receitas e despesas; não tem lançamentos próprios.");
}

test "Patrimônio: the figures, the net worth of each month, the balances with the change in the year, the make-up of the assets" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try setup.seed();
    try setup.open();
    try b.go("/patrimonio");
    try setup.toYear(a, 2026);
    try b.waitSelector("tr[data-row=Nubank]");
    const figures = "return [...document.querySelectorAll('[data-figure]')].map((one) => one.innerText.replace(/\\s+/g, ' ').trim()).join('|');";
    try equalText("Ativo 6.187,50|Passivo 1.500,00|Patrimônio líquido 4.687,50|Crescimento no ano 4.687,50", try b.text(a, figures, .{}));
    try equalText("Nubank|0,00|0,00|0,00|0,00|0,00|0,00|0,00|0,00|0,00|0,00|0,00|6.287,50|6.287,50", try b.text(a, rows_script, .{"tr[data-row=Nubank]"}));
    try equalText("Cartão BTG|0,00|0,00|0,00|0,00|0,00|0,00|0,00|0,00|225,00|450,00|975,00|1.500,00|1.500,00",
        try b.text(a, rows_script, .{"tr[data-row='Cartão BTG']"}));
    try equalText("12", try b.text(a, "return String(document.querySelectorAll('.worth-bars .column').length);", .{}));
    try b.waitText("aside.detail h2", "Composição do ativo");
    try equalText("4", try b.text(a, "return String(document.querySelectorAll('aside.detail [data-part]').length);", .{}));
    try b.wait("!document.querySelector('[data-action=export]')");
}

test "Patrimônio: a value opens its memória de cálculo at the right, Fechar brings back the make-up of the assets" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try setup.seed();
    try setup.open();
    try b.go("/patrimonio");
    try setup.toYear(a, 2026);
    try b.click("tr[data-row=Nubank] td:nth-child(13) button");
    try b.waitText("aside.detail h2", "Nubank · dez/26");
    const lines = "return [...document.querySelectorAll('aside.detail .memory-line')].map((one) => one.innerText.replace(/\\s+/g, ' ').trim()).join('|');";
    try equalText("Saldo anterior 0,00|+ Acréscimos 8.000,00|− Reduções 1.712,50|= Saldo final 6.287,50", try b.text(a, lines, .{}));
    try equalText("4", try b.text(a, "return String(document.querySelectorAll('aside.detail [data-entry]').length);", .{}));
    try b.click("aside.detail [data-entry]");
    try b.waitSelector("aside.drawer [data-action=edit]");
    try b.click("aside.drawer [data-action=close]");
    try b.wait("!document.querySelector('aside.drawer')");
    try b.click("aside.detail [data-action=close]");
    try b.waitText("aside.detail h2", "Composição do ativo");
}

/// Puts `name` with `text` in the file field of Importação, as if picked.
const pick_file_script =
    \\const input = document.querySelector("input[name=file]");
    \\const files = new DataTransfer();
    \\files.items.add(new File([arguments[1]], arguments[0], {type: "text/csv"}));
    \\input.files = files.files;
    \\return "";
;

test "Importação: the file read and reviewed as the server computes it, lines left out, a category picked from a list that filters, Importar" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try setup.seed();
    try setup.open();
    try b.go("/importacao");
    try b.waitSelector("[data-step=file]");
    try equalText("1. Arquivo|2. Revisão|3. Importado", try b.text(a, "return [...document.querySelectorAll('.steps li')].map((one) => one.lastChild.textContent).join('|');", .{}));
    try b.click("[data-action=read]");
    try b.waitText("[data-step=file] .said", "Escolha o arquivo.");

    _ = try b.text(a, pick_file_script, .{ "flash-2026-10.csv", @embedFile("fixtures/flash-statement-2026-10.csv") });
    try b.click("[data-action=read]");
    try b.waitText("[data-describe]", "Flash · Extrato · 02/10/2026 a 27/10/2026");
    try b.click("[data-account=Nubank]");
    try b.wait("document.querySelector('[data-account=Nubank]').classList.contains('primary')");
    try equalText("Total confere|Documento -769,58 · linhas -769,58", try b.text(a, "return [...document.querySelectorAll('[data-total] > *')].slice(0, 2).map((one) => one.textContent).join('|');", .{}));
    try b.waitText("[data-count]", "14 linhas a importar · total -769,58 · 0 já no livro");
    try b.waitText("[data-warning]", "14 linhas marcadas sem categoria: escolha a categoria para importar.");
    try equalText("true", try b.text(a, "return String(document.querySelector('[data-action=import]').disabled);", .{}));
    try equalText("27/10/2026|Farmácia Modelo|Nova|-111,86", try b.text(a, "const cells = document.querySelector('[data-line=\"0\"]').children; return [1, 2, 5, 6].map((at) => cells[at].innerText.trim()).join('|');", .{}));

    _ = try b.text(a, "document.querySelectorAll('[data-line] input[type=checkbox]').forEach((box, at) => { if (at > 0) box.click(); }); return '';", .{});
    try b.waitText("[data-count]", "1 linhas a importar · total -111,86 · 0 já no livro");
    try b.waitText("[data-warning]", "1 linha marcada sem categoria: escolha a categoria para importar.");
    try b.fill("[data-line=\"0\"] [data-combo] input", "merc");
    try b.wait("[...document.querySelectorAll('[data-line=\"0\"] .combo .option')].map((one) => one.textContent).join('|') === 'Despesas › Mercado'");
    try b.click("[data-line=\"0\"] .combo .option");
    try b.wait("document.querySelector('[data-line=\"0\"] [data-combo] input')?.value === 'Despesas › Mercado'");
    try b.wait("!document.querySelector('[data-warning]') && !document.querySelector('[data-action=import]').disabled");
    _ = try b.text(a, "const input = document.querySelector('input[name=description-0]'); input.value = 'Remédios'; input.dispatchEvent(new Event('change')); return '';", .{});
    try b.wait("document.querySelector('input[name=description-0]').value === 'Remédios'");
    try b.fill("input[name=search]", "otica");
    try b.wait("document.querySelectorAll('[data-line]').length === 3");
    try b.click("[data-action=import]");
    try b.waitText(".toast:last-child .text", "Lançamento salvo");
    try b.waitText("[data-step=done] p", "Lançamentos gravados em Nubank: 1.");
    try b.click("[data-action=again]");
    try b.waitSelector("[data-step=file]");
}

test "Prefixos: created, refused, searched, changed and deleted; the review takes what they have, and is computed again after a change" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try setup.seed();
    try setup.open();
    try b.go("/importacao");
    try b.waitSelector("[data-step=file]");
    _ = try b.text(a, pick_file_script, .{ "flash-2026-10.csv", @embedFile("fixtures/flash-statement-2026-10.csv") });
    try b.click("[data-action=read]");
    try b.waitSelector("[data-line=\"6\"]");
    try b.wait("!document.querySelector('.under')");

    try b.click("[role=tab][data-tab='1']");
    try b.waitText("[data-empty]", "Nenhum prefixo cadastrado.");
    try b.click("[data-action=new_prefix]");
    try b.fill(".dialog input[name=prefix]", "posto");
    try b.click(".dialog [data-action=confirm]");
    try b.waitText(".dialog .said", "Preencha a descrição, a categoria ou a anotação.");
    try b.fill(".dialog input[name=description]", "Combustível");
    try b.fill(".dialog [data-combo=category] input", "merc");
    try b.press(".dialog [data-combo=category] input", "Enter", false);
    try b.fill(".dialog input[name=note]", "Carro");
    try b.click(".dialog [data-action=confirm]");
    try b.waitText(".toast:last-child .text", "Prefixo criado");
    const cells = "return [...document.querySelector('[data-prefix=POSTO]').children].slice(0, 5).map((one) => one.textContent).join('|');";
    try b.waitSelector("[data-prefix=POSTO]");
    try equalText("POSTO|Combustível|Despesas › Mercado|Carro|0", try b.text(a, cells, .{}));

    try b.click("[role=tab][data-tab='0']");
    try b.waitText("[data-line=\"6\"] [data-note]", "Anotação: Carro");
    try b.waitText("[data-line=\"6\"] [data-source]", "Prefixo POSTO");
    try b.wait("document.querySelector('input[name=description-6]').value === 'Combustível'");

    try b.click("[role=tab][data-tab='1']");
    try b.waitSelector("[data-prefix=POSTO]");
    try b.click("[data-prefix=POSTO] [data-action=edit]");
    try b.wait("document.querySelector('.dialog [data-combo=category] input').value === 'Despesas › Mercado'");
    try b.fill(".dialog [data-combo=category] input", "nenh");
    try b.press(".dialog [data-combo=category] input", "Enter", false);
    try b.click(".dialog [data-action=confirm]");
    try b.waitText(".toast:last-child .text", "Prefixo alterado");
    try b.waitText("[data-prefix=POSTO] > :nth-child(3)", "—");
    try b.fill("input[name=search]", "nada");
    try b.waitText("[data-empty]", "Nenhum prefixo encontrado.");
    try b.fill("input[name=search]", "combustivel");
    try b.waitSelector("[data-prefix=POSTO]");
    try b.click("[data-prefix=POSTO] [data-action=delete]");
    try b.waitText(".dialog h2", "Excluir prefixo");
    try b.click(".dialog [data-action=confirm]");
    try b.waitText(".toast:last-child .text", "Prefixo excluído");
    try b.waitSelector("[data-empty]");
}

test "Importação: a line already in the book can't be chosen; Trocar arquivo goes back to Arquivo" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try setup.seed();
    try setup.open();
    try b.go("/importacao");
    try b.waitSelector("[data-step=file]");
    _ = try b.text(a, pick_file_script, .{ "flash-2026-10.csv", @embedFile("fixtures/flash-statement-2026-10.csv") });
    try b.click("[data-action=read]");
    try b.waitSelector("[data-account=Nubank]");
    try b.click("[data-account=Nubank]");
    try b.wait("document.querySelector('[data-account=Nubank]').classList.contains('primary')");
    _ = try b.text(a, "document.querySelectorAll('[data-line] input[type=checkbox]').forEach((box, at) => { if (at > 0) box.click(); }); return '';", .{});
    try b.waitText("[data-count]", "1 linhas a importar · total -111,86 · 0 já no livro");
    try b.fill("[data-line=\"0\"] [data-combo] input", "merc");
    try b.waitSelector("[data-line=\"0\"] .combo .option");
    try b.click("[data-line=\"0\"] .combo .option");
    try b.wait("!document.querySelector('[data-action=import]').disabled");
    try b.click("[data-action=import]");
    try b.waitSelector("[data-step=done]");
    try b.click("[data-action=again]");
    _ = try b.text(a, pick_file_script, .{ "flash-2026-10.csv", @embedFile("fixtures/flash-statement-2026-10.csv") });
    try b.click("[data-action=read]");
    try b.waitSelector("[data-account=Nubank]");
    try b.click("[data-account=Nubank]");
    try b.wait("document.querySelector('[data-line=\"0\"]')?.classList.contains('off')");
    try equalText("false|Já no livro", try b.text(a, "const line = document.querySelector('[data-line=\"0\"]'); return Boolean(line.querySelector('input[type=checkbox]')) + '|' + line.children[5].innerText.trim();", .{}));
    try b.wait("document.querySelector('[data-line=\"9\"] [data-combo] input')?.value === 'Despesas › Mercado'");
    // Imported with no description, the line was written with the name of the bank, which the history now suggests.
    try equalText("Farmácia Modelo", try b.text(a, "return document.querySelector('input[name=description-9]').value;", .{}));
    try b.click("[data-action=change_file]");
    try b.waitSelector("[data-step=file]");
}

test "Conflitos: what it is for, and none in the queue" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    try setup.open();
    try b.go("/conflitos");
    try b.waitText("[data-empty]", "Nenhum conflito.");
    try b.waitText(".conflicts > p.muted:first-child", "Lançamentos feitos em outro aparelho que caíram em mês já fechado ou em conta apagada. Ficam fora dos saldos até você decidir.");
}

test "Configuração: the time refused by the server is said; what is saved is kept on this device and the toast follows it" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try setup.open();
    try b.go("/configuracao");
    try b.waitSelector("input[name=seconds]");
    try equalText("3|6|3", try b.text(a, "return [document.querySelector('input[name=seconds]').value, ...['position', 'limit'].map((name) => document.querySelector(`[data-field=${name}] [aria-pressed=true]`).dataset.choice)].join('|');", .{}));
    try equalText("No alto, à esquerda|No alto, ao centro|No alto, à direita|Embaixo, à esquerda|Embaixo, ao centro|Embaixo, à direita", try b.text(a, "return [...document.querySelectorAll('[data-field=position] button')].map((one) => one.textContent).join('|');", .{}));
    try b.fill("input[name=seconds]", "61");
    try b.click("[data-action=save]");
    try b.waitText(".settings .said", "O tempo de exibição do aviso deve ser de 1 a 60 segundos inteiros");
    try b.fill("input[name=seconds]", "6");
    try b.waitText(".settings .said", "");
    try b.fill("input[name=seconds]", " 5 ");
    try b.click("[data-field=position] [data-choice=\"1\"]");
    try b.click("[data-field=limit] [data-choice=\"2\"]");
    try b.click("[data-action=save]");
    try b.waitText(".toast:last-child .text", "Configuração salva");
    try equalText("5|1|2|toasts pos-1", try b.text(a, "return ['DURATION_TOAST', 'TOAST_POSITION', 'TOAST_LIMIT'].map((name) => localStorage.getItem('dracma.settings.' + name)).join('|') + '|' + document.querySelector('.toasts').className;", .{}));
    try b.waitText(".settings .said", "");
    // With the account of the user, and not only in this browser.
    try equalText("5", setup.served.api.memory.store.preference("DURATION_TOAST"));
    _ = try b.run(a, "localStorage.clear(); return Account.load().then(() => null);", .{});
    try b.wait("localStorage.getItem('dracma.settings.TOAST_LIMIT') === '2'");
    try b.click(".footer [data-scheme=dark]");
    try b.waitText(".toast:last-child .text", "Tema alterado");
    _ = try b.run(a, "localStorage.removeItem('dracma.scheme');", .{});
    try b.wait("(Account.load(), localStorage.getItem('dracma.scheme') === 'dark')");
}

/// The font of the body text as shown in the side bar and in the screens, by its zoom, and what is kept of both.
const fonts_script =
    \\const shown = (name) => Math.round(Number(getComputedStyle(document.querySelector(name)).zoom) * 14);
    \\return [shown(".side"), shown(".main"), localStorage.getItem("dracma.settings.FONT_SIDE"), localStorage.getItem("dracma.settings.FONT_SCREENS")].join("|");
;

/// The wheel over the part arguments[0], by arguments[1], with Control or not; whether the browser was kept from its own.
const wheel_script =
    \\const event = new WheelEvent("wheel", {deltaY: arguments[1], ctrlKey: arguments[2], bubbles: true, cancelable: true});
    \\document.querySelector(arguments[0]).dispatchEvent(event);
    \\return String(event.defaultPrevented);
;

test "Configuração: Control and the wheel change the font under the pointer; the numbers of the display are checked and used" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try setup.open();
    try b.go("/configuracao");
    try b.waitSelector("[data-display]");
    try equalText("14|14||", try b.text(a, fonts_script, .{}));
    try equalText("false", try b.text(a, wheel_script, .{ ".main .screen", 120, false }));
    try equalText("true", try b.text(a, wheel_script, .{ ".main .screen", -120, true }));
    try equalText("true", try b.text(a, wheel_script, .{ ".side .menu", 120, true }));
    try equalText("13|15|13|15", try b.text(a, fonts_script, .{}));
    try equalText("1|13|15", try b.text(a, "return [...document.querySelectorAll('[data-display] input')].map((one) => one.value).join('|');", .{}));
    try b.fill("input[name=FONT_SIDE]", "25");
    try b.click("[data-display] [data-action=save]");
    try b.waitText("[data-display] .said", "A fonte da barra lateral deve ser de 10 a 24 px inteiros");
    try b.fill("input[name=FONT_SIDE]", "18");
    try b.fill("input[name=SCROLL_FACTOR]", "3");
    try b.click("[data-display] [data-action=save]");
    try b.waitText(".toast:last-child .text", "Configuração salva");
    try equalText("18|15|18|15", try b.text(a, fonts_script, .{}));
    // The part under the wheel goes three times as far.
    const table =
        \\const box = document.createElement("div");
        \\box.id = "tall";
        \\box.style = "height: 100px; overflow-y: auto";
        \\box.append(document.createElement("div"));
        \\box.firstChild.style.height = "5000px";
        \\document.querySelector(".main .screen").append(box);
        \\box.firstChild.dispatchEvent(new WheelEvent("wheel", {deltaY: 100, bubbles: true, cancelable: true}));
        \\return String(Math.round(box.scrollTop));
    ;
    try equalText("300", try b.text(a, table, .{}));
}

test "Configuração: the tab Sobre says what the program is; the screen opens on Geral" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try setup.open();
    try b.go("/configuracao");
    const chosen = "return [...document.querySelectorAll('[role=tab]')].map((tab) => tab.textContent + ':' + tab.ariaSelected).join('|') + '|' + document.querySelectorAll('.tab-page:not([hidden]) [data-about]').length;";
    try b.waitSelector("[role=tab]");
    try equalText("Geral:true|Sobre:false|0", try b.text(a, chosen, .{}));
    try b.click("[data-tab='1']");
    try equalText("Geral:false|Sobre:true|5", try b.text(a, chosen, .{}));
    try equalText("Programa|Dados|Fonte|Ícones|Valores", try b.text(a, "return [...document.querySelectorAll('[data-about]')].map((one) => one.dataset.about).join('|');", .{}));
    try b.click(".foot [data-nav=ledger]");
    try b.waitText(".bar .title", "Livro e membros");
    try b.click(".footer [data-nav=settings]");
    try b.waitSelector("[role=tab]");
    try equalText("Geral:true|Sobre:false|0", try b.text(a, chosen, .{}));
}

test "Administração: in the menu of an administrator; the password typed again, the mode with its health, and Sair do modo" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    setup.served.api.routes.admins = &Api.admins;
    try setup.open();
    const feet = "return [...document.querySelectorAll('.foot .nav-item')].map((item) => item.textContent).join('|');";
    try equalText("Conflitos|Livro e membros|Administração", try b.text(a, feet, .{}));

    try b.click(".foot [data-nav=admin]");
    try b.waitText(".bar .title", "Administração");
    try b.waitText(".dialog h2", "Confirme sua senha");
    try b.fill(".dialog input[name=password]", "errada");
    try b.click(".dialog [data-action=confirm]");
    try b.waitText(".dialog .said", "Senha incorreta.");
    try b.fill(".dialog input[name=password]", "segredo123");
    try b.click(".dialog [data-action=confirm]");
    try b.wait("document.querySelector('.toast:last-child .text')?.textContent.startsWith('Modo administrador ativo até')");
    try b.waitSelector("[data-banner]");
    try b.waitSelector("[data-card]");
    const cards = "return [...document.querySelectorAll('[data-card]')].map((one) => one.dataset.card).join('|');";
    try equalText("Processo|Pool de conexões|PostgreSQL|Threads e conexões|HTTP · últimos 5 min|Sessões", try b.text(a, cards, .{}));
    try equalText("5", try b.text(a, "return String(document.querySelectorAll('[data-minute]').length);", .{}));
    try equalText("2", try b.text(a, "return String(document.querySelectorAll('[data-notice]').length);", .{}));

    try b.fill("[data-combo=level] input", "Err");
    try b.press("[data-combo=level] input", "Enter", false);
    try b.wait("document.querySelectorAll('[data-notice]').length === 1 && document.querySelector('[data-notice=failure]')");

    try b.click("[data-signup] [data-action=generate]");
    try b.waitText("[data-signup] .said", "Informe um CPF válido.");
    try b.fill("[data-signup] input[name=code-login]", "11144477735");
    try b.click("[data-signup] [data-action=generate]");
    try b.waitText(".toast:last-child .text", "Código de cadastro gerado");
    try b.wait("/^[A-Z0-9]{4}-[A-Z0-9]{4}$/.test(document.querySelector('[data-code]').textContent)");

    try b.click("[data-action=refresh]");
    try b.waitText(".toast:last-child .text", "Saúde atualizada");

    // Manutenção: the totals recalculated once confirmed, and the last recalculation.
    try b.click("[role=tab][data-tab='1']");
    try b.waitText("[data-totals] [data-empty]", "Nenhum recálculo desde que o processo começou.");
    try b.click("[data-action=recount]");
    try b.waitText(".dialog h2", "Recalcular totalizadores");
    try b.click(".dialog [data-action=cancel]");
    try b.wait("!document.querySelector('.dialog')");
    try b.click("[data-action=recount]");
    try b.click(".dialog [data-action=confirm]");
    try b.waitText(".toast:last-child .text", "Totalizadores recalculados: nada a corrigir");
    try b.waitText("[data-total=last]", "hoje, 09:05");
    try b.waitText("[data-total=fixed]", "0");
    setup.served.api.totals.found.fixed = 4;
    try b.click("[data-action=recount]");
    try b.click(".dialog [data-action=confirm]");
    try b.waitText(".toast:last-child .text", "Totalizadores recalculados: 4 corrigidos");
    try b.waitText("[data-total=fixed].attention", "4");
    setup.served.api.totals.fails = true;
    try b.click("[data-action=recount]");
    try b.click(".dialog [data-action=confirm]");
    try b.waitText(".toast:last-child .text", "O recálculo falhou no banco. Os livros já conferidos ficaram certos; tente de novo.");
    try b.waitText("[data-total=fixed]", "4");
    try b.click("[data-banner] [data-action=leave]");
    try b.waitText(".toast:last-child .text", "Modo administrador encerrado");
    try b.waitSelector("[data-locked]");
}

// Condutores de leiaute: o que foi recusado aparece sem mover nada. Testes novos, à parte da navegação acima.

/// The rectangle of the first part that `selector` finds, as "x,y,w,h" in whole pixels.
fn box(b: *Browser, a: std.mem.Allocator, selector: []const u8) ![]const u8 {
    const script = "const r = document.querySelector(arguments[0]).getBoundingClientRect(); " ++
        "return [r.x, r.y, r.width, r.height].map(Math.round).join(',');";
    return b.text(a, script, .{selector});
}

test "leiaute: Entrar, Criar usuário and Novo livro keep their size when what was refused shows; a long text is cut" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try b.go("/");
    try b.waitText("[data-form=sign_in] h1", "Entrar");
    const form = try box(b, a, "[data-form=sign_in]");
    const enter = try box(b, a, "[data-action=enter]");
    try equalText("17", try b.text(a, "return String(document.querySelector('[data-form=sign_in] .said').offsetHeight);", .{}));
    try b.fill("[data-form=sign_in] input[name=login]", "52998224725");
    try b.fill("[data-form=sign_in] input[name=password]", "errada123");
    try b.click("[data-action=enter]");
    try b.waitText("[data-form=sign_in] .said", "CPF ou senha não conferem.");
    try equalText(form, try box(b, a, "[data-form=sign_in]"));
    try equalText(enter, try box(b, a, "[data-action=enter]"));

    try b.click("[data-action=create]");
    try b.waitText("[data-form=create_user] h1", "Criar usuário");
    const created = try box(b, a, "[data-form=create_user]");
    try b.fill("[data-form=create_user] input[name=login]", "Maria!");
    try b.click("[data-form=create_user] [data-action=create]");
    try b.waitText("[data-form=create_user] .said", "Informe um CPF válido.");
    try equalText(created, try box(b, a, "[data-form=create_user]"));
    try b.wait("document.querySelector('[data-form=create_user] .said').title === document.querySelector('[data-form=create_user] .said').textContent");

    try setup.signIn();
    const novel = try box(b, a, "[data-section=new]");
    try b.click("[data-section=new] [data-action=create]");
    try b.waitText("[data-section=new] .said", "Informe o nome do livro.");
    try equalText(novel, try box(b, a, "[data-section=new]"));
}

test "leiaute: a dialog keeps its size and place when what was refused shows" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try setup.seed();
    try setup.open();
    try b.go("/plano-de-contas");
    try b.waitSelector("[data-row=Mercado]");
    try b.click("[data-action=screen_action]");
    try b.waitText(".dialog .heading", "Nova conta");
    const dialog = try box(b, a, ".dialog");
    const confirm = try box(b, a, ".dialog [data-action=confirm]");
    try b.click(".dialog [data-action=confirm]");
    try b.wait("document.querySelector('.dialog .said').textContent !== ''");
    try equalText(dialog, try box(b, a, ".dialog"));
    try equalText(confirm, try box(b, a, ".dialog [data-action=confirm]"));
}

test "leiaute: Configuração keeps its form when the time is refused" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try setup.open();
    try b.go("/configuracao");
    try b.waitSelector("input[name=seconds]");
    const save = try box(b, a, "[data-action=save]");
    try b.fill("input[name=seconds]", "61");
    try b.click("[data-action=save]");
    try b.waitText(".settings .said", "O tempo de exibição do aviso deve ser de 1 a 60 segundos inteiros");
    try equalText(save, try box(b, a, "[data-action=save]"));
}

test "leiaute: the server out of reach floats over the window; Entrar stays where it was" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try b.go("/");
    try b.waitText("[data-form=sign_in] h1", "Entrar");
    const form = try box(b, a, "[data-form=sign_in]");
    const brand = try box(b, a, ".brand-block");
    const port = setup.served.server.port();
    setup.served.server.stop();
    try b.fill("[data-form=sign_in] input[name=login]", "52998224725");
    try b.fill("[data-form=sign_in] input[name=password]", "segredo123");
    try b.click("[data-action=enter]");
    try b.wait("!document.querySelector('[data-panel=offline]').classList.contains('hidden')");
    try equalText(form, try box(b, a, "[data-form=sign_in]"));
    try equalText(brand, try box(b, a, ".brand-block"));
    try equalText("fixed", try b.text(a, "return getComputedStyle(document.querySelector('[data-panel=offline]')).position;", .{}));
    try setup.served.listen(port);
}

test "leiaute: Orçamento keeps its grid where it is when a value is refused" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try setup.seed();
    try setup.open();
    try b.go("/orcamento");
    try b.waitSelector("[data-row=Salário] button");
    try b.click("[data-row=Salário] button");
    try b.waitSelector("[data-editing] input");
    // Measured with the cell open: the field of the cell is what changes the row, not the refusal.
    const grid = try box(b, a, ".grid-scroll");
    try b.fill("[data-editing] input", "abc");
    try b.press("[data-editing] input", "Enter", false);
    try b.waitText(".budget .said", "Valor inválido: use números como 1.234,56.");
    try equalText(grid, try box(b, a, ".grid-scroll"));
}

test "leiaute: opening a level of a list moves nothing else: Orçamento and Evolução" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try setup.seed();
    try setup.open();
    // In a window too low for the open list: it scrolls inside, the rest stays.
    for ([_][]const u8{ "/orcamento", "/evolucao" }) |path| {
        try b.go(path);
        try b.waitSelector("[data-row=Moradia] .toggle");
        // Evolução opens at its last columns, placed only after it is drawn: measured before, they would seem to move.
        const placed = if (std.mem.eql(u8, path, "/evolucao"))
            "(() => { const s = document.querySelector('.grid-scroll'); return s.scrollLeft + s.clientWidth >= s.scrollWidth - 1; })()"
        else
            "true";
        try b.wait(placed);
        const parts = [_][]const u8{ ".grid-box", ".grid-scroll", "table.grid thead th:first-child", "table.grid thead th:nth-child(2)" };
        var before: [parts.len][]const u8 = undefined;
        for (parts, &before) |part, *rect| rect.* = try box(b, a, part);
        try b.click("[data-row=Moradia] .toggle");
        try b.waitSelector("[data-row=Aluguel]");
        try b.wait(placed);
        for (parts, before) |part, rect| try equalText(rect, try box(b, a, part));
        try b.click("[data-row=Moradia] .toggle");
        try b.wait("!document.querySelector('[data-row=Aluguel]')");
        try b.wait(placed);
        for (parts, before) |part, rect| try equalText(rect, try box(b, a, part));
    }
}

// Fora da navegação: o que não passa de um livro, de um usuário ou de uma tela para outra.

test "nothing a screen keeps passes to the ledger opened next: the accounts checked, the file being imported, the search" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try setup.seed();
    try setup.open();
    const visit = "App.go(arguments[0]); return '';";
    _ = try b.text(a, visit, .{"/extrato"});
    try b.click("[data-show=planned]");
    try b.waitSelector("[data-show=planned].current");
    _ = try b.text(a, visit, .{"/importacao"});
    try b.waitSelector("[data-step=file]");
    _ = try b.text(a, pick_file_script, .{ "flash-2026-10.csv", @embedFile("fixtures/flash-statement-2026-10.csv") });
    try b.click("[data-action=read]");
    try b.waitSelector("[data-describe]");

    try b.click("[data-action=choose]");
    try b.click("[data-ledger=Casa]");
    try b.waitText(".bar .title", "Início");
    _ = try b.text(a, visit, .{"/importacao"});
    try b.waitSelector("[data-step=file]");
    _ = try b.text(a, visit, .{"/extrato"});
    try b.waitSelector("[data-show=both].current");
}

test "a dialog closes when another screen is shown" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    try setup.seed();
    try setup.open();
    try b.go("/plano-de-contas");
    try b.waitSelector("[data-row=Mercado]");
    try b.click("[data-action=screen_action]");
    try b.waitSelector(".dialog");
    _ = try b.text(arena.allocator(), "App.go('/extrato'); return '';", .{});
    try b.waitText(".bar .title", "Extrato");
    try b.wait("!document.querySelector('.dialog')");
}

test "Lançar with the server out of reach says so" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    try setup.seed();
    try setup.open();
    try b.go("/extrato");
    try b.waitSelector("[data-show=both].current");
    const port = setup.served.server.port();
    setup.served.server.stop();
    try b.click("[data-action=screen_action]");
    try b.waitText(".toast:last-child .text", "Não foi possível falar com o servidor.");
    try setup.served.listen(port);
}

test "the CSV quotes what divides fields and lines, and leaves no formula; an amount stays one" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    try b.go("/");
    const script = "return Screens.csv([['Casa; \"nova\"', '-1.234,56'], ['=1+1', '-x'], ['Aluguel', '0,00']]);";
    try equalText("\"Casa; \"\"nova\"\"\";-1.234,56\n'=1+1;'-x\nAluguel;0,00", try b.text(arena.allocator(), script, .{}));
}

/// Holds the next call of `method` to an address with `part`, until `release_script` lets it go; `status` other than 0
/// answers it with that status and no body, or, when 409, with `ledger.changed`, instead of asking the server.
const hold_script =
    \\const [method, part, status] = arguments;
    \\const real = window.fetch;
    \\window.held = false;
    \\window.fetch = (address, options) => {
    \\    if (window.held || options.method !== method || !address.includes(part)) return real(address, options);
    \\    window.held = true;
    \\    return new Promise((resolve) => { window.release = resolve; }).then(() => {
    \\        window.fetch = real;
    \\        if (status === 0) return real(address, options);
    \\        const refused = {kind: "rule", key: "ledger.changed"};
    \\        return new Response(status === 409 ? Protobuf.encode("access.Refused", refused) : null, {status});
    \\    });
    \\};
    \\return "";
;
const release_script = "window.release(); return '';";

test "an amount typed: a dot alone starts the cents before one or two digits, and what is past the wire never wraps around" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    try b.go("/");
    const script =
        \\return ["1.234,56", "1234.56", "1.50", "1.234", "R$ -1.234,5", "99999999999999999999", "", "abc", "1.23.4"]
        \\    .map((text) => String(Money.parse(text))).join(" ");
    ;
    const expected = "123456 123456 150 123400 -123450 9223372036854775807 null null null";
    try equalText(expected, try b.text(arena.allocator(), script, .{}));
}

test "a 401 that comes late, of a session already closed, leaves the session opened since" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try setup.open();
    _ = try b.text(a, hold_script, .{ "GET", "/late", 401 });
    const ask = "App.api('GET', '/late').catch((error) => { window.late = error instanceof App.Expired; }); return '';";
    _ = try b.text(a, ask, .{});
    try b.wait("window.held");
    _ = try b.text(a, "App.session.set({...App.session.get(), token: 'another'}); return '';", .{});
    _ = try b.text(a, release_script, .{});
    try b.wait("window.late === true");
    try equalText("another", try b.text(a, "return App.session.get()?.token ?? 'none';", .{}));
}

test "Escape in a list open in a dialog closes the list alone; the next one closes the dialog" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    try setup.seed();
    try setup.open();
    try b.go("/plano-de-contas");
    try b.waitSelector("[data-row=Mercado]");
    try b.click("[data-action=screen_action]");
    try b.fill("[data-combo=type] input", "rec");
    try b.waitSelector("[data-combo=type] .options:not(.hidden)");
    try b.press("[data-combo=type] input", "Escape", false);
    try b.waitSelector(".dialog [data-combo=type] .options.hidden");
    try b.press("[data-combo=type] input", "Escape", false);
    try b.wait("!document.querySelector('.dialog')");
}

test "a dialog closed while it sends: what the server refuses is said in a notice" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try setup.seed();
    try setup.open();
    try b.go("/extrato");
    try b.waitSelector("[data-show=both].current");
    try b.click("[data-action=screen_action]");
    try b.waitText(".dialog .heading", "Novo lançamento");
    _ = try b.text(a, hold_script, .{ "POST", "/transactions", 0 });
    try b.click(".dialog [data-action=confirm]");
    try b.wait("window.held");
    try b.click(".dialog [data-action=cancel]");
    try b.wait("!document.querySelector('.dialog')");
    _ = try b.text(a, release_script, .{});
    try b.waitText(".toast:last-child .text", "Escolha as duas contas na lista.");
}

test "a change made on what another person changed reads the screen again" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try setup.seed();
    try setup.open();
    try b.go("/plano-de-contas");
    try b.waitSelector("[data-row=Mercado]");
    _ = try b.text(a, "document.querySelector('[data-row=Mercado]').dataset.old = ''; return '';", .{});
    try b.click("[data-action=screen_action]");
    _ = try b.text(a, hold_script, .{ "POST", "/chart/accounts", 409 });
    try b.click(".dialog [data-action=confirm]");
    try b.wait("window.held");
    _ = try b.text(a, release_script, .{});
    try b.waitText(".dialog .said", "Outra pessoa alterou o livro; ele foi lido de novo.");
    try b.waitSelector("[data-row=Mercado]:not([data-old])");
}

test "Orçamento: a dot alone starts the cents, an amount past the limit is refused, and another year takes the refusal away" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    try setup.seed();
    try setup.open();
    try b.go("/orcamento");
    try setup.toYear(arena.allocator(), 2027);
    try b.click("[data-row=Salário] button[aria-label='Salário, janeiro']");
    try b.fill("[data-editing] input", "1.50");
    try b.press("[data-editing] input", "Tab", false);
    try b.waitText("[data-row=Salário] .cell:nth-child(2) button", "1,50");
    try b.waitSelector("[data-editing] input[aria-label='Salário, fevereiro']");
    try b.fill("[data-editing] input", "184467440737095516,17");
    try b.press("[data-editing] input", "Enter", false);
    try b.wait("document.querySelector('.budget .said')?.textContent.startsWith('Nenhum valor do orçamento deve passar de')");
    try b.click("[data-action=next]");
    try b.waitText(".period .shown", "2028");
    try b.wait("document.querySelector('.budget .said')?.textContent === '' && !document.querySelector('[data-editing]')");
}

test "Conflitos: an answer that comes after the one of the last search is left" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try setup.open();
    _ = try b.text(a, hold_script, .{ "GET", "/conflicts", 403 });
    _ = try b.text(a, "App.go('/conflitos'); return '';", .{});
    try b.wait("window.held");
    _ = try b.text(a, "Shell.refresh(); return '';", .{});
    try b.waitSelector(".conflicts [data-empty]");
    _ = try b.text(a, release_script, .{});
    _ = try b.text(a, "setTimeout(() => { window.settled = true; }, 200); return '';", .{});
    try b.wait("window.settled");
    try b.waitSelector(".conflicts [data-empty]");
}

test "Importação: Cancelar with a review on its way stays in Arquivo when its answer comes" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try setup.seed();
    try setup.open();
    try b.go("/importacao");
    try b.waitSelector("[data-step=file]");
    _ = try b.text(a, pick_file_script, .{ "flash-2026-10.csv", @embedFile("fixtures/flash-statement-2026-10.csv") });
    try b.click("[data-action=read]");
    try b.waitSelector("[data-account=Nubank]");
    _ = try b.text(a, hold_script, .{ "POST", "/import/review", 0 });
    try b.click("[data-account=Nubank]");
    try b.wait("window.held");
    try b.click("[data-action=cancel]");
    try b.waitSelector("[data-step=file]");
    _ = try b.text(a, release_script, .{});
    _ = try b.text(a, "setTimeout(() => { window.settled = true; }, 500); return '';", .{});
    try b.wait("window.settled");
    try b.waitSelector("[data-step=file]");
}

test "Plano de contas: with a search, the lists of the dialogs have the accounts as they are now" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    try setup.seed();
    try setup.open();
    try b.go("/plano-de-contas");
    try b.waitSelector("[data-row=Mercado]");
    try b.fill("input[name=search]", "alug");
    try b.wait("document.querySelectorAll('.table.tree .line').length === 3");
    // An account of the third level takes none under it.
    try b.wait("document.querySelector('[data-row=Moradia] [data-action=add]') && !document.querySelector('[data-row=Aluguel] [data-action=add]')");
    try b.click("[data-action=screen_action]");
    try b.fill(".dialog [data-field=name] input", "Aluguel de carro");
    try b.fill("[data-combo=parent] input", "desp");
    try b.press("[data-combo=parent] input", "Enter", false);
    try b.click(".dialog [data-action=confirm]");
    try b.waitSelector("[data-row='Aluguel de carro']");
    try b.click("[data-action=screen_action]");
    try b.fill("[data-combo=parent] input", "de carro");
    try b.wait("[...document.querySelectorAll('[data-combo=parent] .options:not(.hidden) .option')].map((one) => one.textContent.trim()).join('|') === 'Aluguel de carro'");
}

test "F5 before the pause is over: the page counts the seconds left, and goes on by itself" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    try setup.seed();
    try setup.open();
    try b.go("/plano-de-contas");
    try b.waitSelector("[data-row=Mercado]");
    setup.served.api.open.setReloadPause(4);
    _ = try b.run(arena.allocator(), "location.reload();", .{});
    try b.wait("/^Aguarde [1-4] s para recarregar de novo\\.$/.test(document.querySelector('.reload-wait')?.textContent)");
    try b.wait("!document.querySelector('[data-row=Mercado]')");
    try b.waitSelector("[data-row=Mercado]");
    try b.wait("!document.querySelector('.reload-wait')");
}

test "Administração: the pause between reloads, refused out of its limits and kept within them" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const b = &setup.browser;
    setup.served.api.routes.admins = &Api.admins;
    setup.served.api.open.setReloadPause(7);
    try setup.open();
    try b.click(".foot [data-nav=admin]");
    try b.fill(".dialog input[name=password]", "segredo123");
    try b.click(".dialog [data-action=confirm]");
    try b.waitSelector("[data-pause]");
    try b.wait("document.querySelector('input[name=reload-pause]').value === '7'");
    try b.fill("input[name=reload-pause]", "61");
    try b.click("[data-action=save_pause]");
    try b.waitText("[data-pause] .said", "Informe a pausa em segundos inteiros, de 1 a 60.");
    try b.fill("input[name=reload-pause]", "12");
    try b.click("[data-action=save_pause]");
    try b.waitText(".toast:last-child .text", "Pausa entre recargas: 12 s");
    try std.testing.expectEqual(@as(u32, 12), setup.served.api.open.reloadPause());
}

test {
    _ = @import("screens_match.zig");
}
