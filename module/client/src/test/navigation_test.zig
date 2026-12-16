//! Navegação do protótipo aprovado ("Protótipo Dracma desktop"): o menu, a ordem e o nome de cada tela, o que a linha
//! de ferramentas de cada uma tem e onde levam as ações. O protótipo é a fonte da verdade: estes testes não mudam
//! depois de aprovado; quando a navegação tiver de mudar, muda primeiro o protótipo (AGENTS.md).
const std = @import("std");
const shells = @import("app/shell.zig");
const screens = @import("app/screens/screens.zig");
const desks = @import("support/desk.zig");
const uis = @import("ui/ui.zig");

const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const strings = std.testing.expectEqualStrings;
const Desk = desks.Desk;
const Screen = shells.Screen;

/// The menu, top to bottom, with each name as the prototype has it; then its foot.
const menu = [_]struct { Screen, []const u8 }{
    .{ .home, "Início" },
    .{ .statement, "Extrato" },
    .{ .installments, "Parcelamentos" },
    .{ .budget, "Orçamento" },
    .{ .projects, "Projetos" },
    .{ .evolution, "Evolução" },
    .{ .net_worth, "Patrimônio" },
    .{ .importing, "Importação" },
    .{ .chart, "Plano de contas" },
};
const foot = [_]struct { Screen, []const u8 }{
    .{ .conflicts, "Conflitos" },
    .{ .settings, "Configuração" },
    .{ .about, "Sobre" },
    .{ .gallery, "Componentes" },
};

/// The tools of each screen: period, search and action.
const tools = [_]struct { Screen, shells.Period, bool, ?[]const u8 }{
    .{ .home, .none, false, null },
    .{ .statement, .month, true, "Lançar" },
    .{ .installments, .month, true, null },
    .{ .budget, .year, true, null },
    .{ .projects, .none, false, "Novo projeto" },
    .{ .evolution, .year, true, null },
    .{ .net_worth, .year, true, null },
    .{ .importing, .none, true, null },
    .{ .chart, .none, true, "Nova conta" },
    .{ .conflicts, .none, true, null },
    .{ .settings, .none, false, null },
    .{ .about, .none, false, null },
    .{ .gallery, .none, false, null },
};

test "the menu: its screens in the prototype's order, each with its name; the app opens on Início" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try equal(Screen.home, desk.application.shell.screen);
    try desk.example(.home);
    var y: i32 = 0;
    for (menu ++ foot, 0..) |item, index| {
        try strings(item[1], shells.titles.get(item[0]));
        const where = desk.rect(desks.side.child(if (index < menu.len) "menu" else "foot").child(@tagName(item[0])));
        try expect(where.w > 0 and where.y > y);
        y = where.y;
    }
}

test "each item of the menu opens its screen; the top bar has only its name" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.home);
    for (menu ++ foot, 0..) |item, index| {
        try desk.click(desks.side.child(if (index < menu.len) "menu" else "foot").child(@tagName(item[0])));
        try equal(item[0], desk.application.shell.screen);
        try expect(desk.rect(desks.bar.child("title")).w > 0);
        for ([_][]const u8{ "period", "find", "action" }) |part| try equal(@as(i32, 0), desk.rect(desks.bar.child(part)).w);
    }
}

test "the tools of each screen, at the top of its content" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.home);
    for (tools) |item| {
        const top = screens.top(item[0]);
        try equal(item[1], top.period);
        try equal(item[2], top.search);
        if (item[3]) |label| try strings(label, top.action.?) else try expect(top.action == null);
        desk.application.shell.screen = item[0];
        try desk.draw();
        try desk.draw();
        try equal(item[1] != .none, desk.rect(desks.tools.child("period")).w > 0);
        try equal(item[2], desk.rect(desks.tools.child("find")).w > 0);
        try equal(item[3] != null, desk.rect(desks.tools.child("action")).w > 0);
    }
}

test "the actions open their dialogs, and Escape takes them away" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.home);
    const dialogs = [_]struct { Screen, []const u8 }{ .{ .statement, "entry" }, .{ .projects, "project" }, .{ .chart, "account" } };
    for (dialogs) |item| {
        desk.application.shell.screen = item[0];
        try desk.draw();
        try desk.click(desks.tools.child("action"));
        try expect(desk.rect(uis.Id.root.child(item[1]).child("card")).w > 0);
        try desk.key(.escape);
        try equal(@as(i32, 0), desk.rect(uis.Id.root.child(item[1]).child("card")).w);
    }
}

test "Projetos keeps its search at the side, over its list" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.projects);
    try expect(desk.rect(desks.content.child("screen").child("body").child("aside").child("search")).w > 0);
}

test "a value of Evolução opens its memória de cálculo; one of Patrimônio shows it in the panel at the side" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.evolution);
    const grid = desks.content.child("screen").child("grid");
    try desk.click(grid.child("body").child("values").at(4).at(11));
    try expect(desk.rect(desks.content.child("memory").child("card")).w > 0);
    desk.application.shell.screen = .net_worth;
    try desk.draw();
    try desk.draw();
    const main = desks.content.child("screen").child("main");
    try desk.click(main.child("grid").child("body").child("values").at(0).at(11));
    try expect(desk.application.screens.net_worth.memory != null);
}
