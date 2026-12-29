//! Navegação do protótipo aprovado ("Protótipo Dracma desktop"): o menu, a ordem e o nome de cada tela, o que a linha
//! de ferramentas de cada uma tem e onde levam as ações. O protótipo é a fonte da verdade: estes testes não mudam
//! depois de aprovado; quando a navegação tiver de mudar, muda primeiro o protótipo (AGENTS.md).
const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const strings = std.testing.expectEqualStrings;

const shells = @import("infrastructure/ui/shell/shell.zig");
const Screen = shells.Screen;
const desks = @import("support/desk.zig");
const Desk = desks.Desk;

/// The groups of the menu, top to bottom, each with its screens and their names as the prototype has them; then its
/// foot; Configuração is an icon beside the theme. One group is open at a time (a sanfona).
const groups = [_]struct { shells.Group, []const u8, []const struct { Screen, []const u8 } }{
    .{ .reports, "Relatórios", &.{ .{ .home, "Início" }, .{ .evolution, "Evolução" }, .{ .net_worth, "Patrimônio" } } },
    .{ .records, "Cadastro", &.{ .{ .chart, "Plano de contas" }, .{ .projects, "Projetos" }, .{ .budget, "Orçamento" } } },
    .{ .entries, "Lançamentos", &.{ .{ .statement, "Extrato" }, .{ .installments, "Parcelamentos" }, .{ .importing, "Importação" } } },
};
const foot = [_]struct { Screen, []const u8 }{
    .{ .conflicts, "Conflitos" },
};

const settings = desks.side.child("footer").child("scheme").child("settings");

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
};

test "the menu: its groups in the prototype's order, each with its screens and their names, one open at a time; the app opens on Início" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try equal(Screen.home, desk.application.shell.screen);
    try desk.example(.home);
    try equal(@as(?shells.Group, .reports), desk.application.shell.opened);
    var top: i32 = 0;
    var y: i32 = 0;
    for (groups) |group| {
        try strings(group[1], shells.group_titles.get(group[0]));
        const head = desks.side.child("menu").child(@tagName(group[0])).child("head");
        if (desk.application.shell.opened != group[0]) try desk.click(head);
        try equal(@as(?shells.Group, group[0]), desk.application.shell.opened);
        try expect(desk.rect(head).y > top);
        top = desk.rect(head).y;
        y = top;
        for (group[2]) |item| {
            try strings(item[1], shells.titles.get(item[0]));
            const where = desk.rect(desks.side.child("menu").child(@tagName(group[0])).child("items").child(@tagName(item[0])));
            try expect(where.w > 0 and where.y > y);
            y = where.y;
        }
        for (groups) |other| try equal(other[0] == group[0], desk.rect(desks.side.child("menu").child(@tagName(other[0])).child("items")).w > 0);
    }
    for (foot) |item| {
        try strings(item[1], shells.titles.get(item[0]));
        const where = desk.rect(desks.side.child("foot").child(@tagName(item[0])));
        try expect(where.w > 0 and where.y > y);
        y = where.y;
    }
    try strings("Configuração", shells.titles.get(.settings));
    const gear = desk.rect(settings);
    const system = desk.rect(desks.side.child("footer").child("scheme").child("system"));
    try expect(gear.w > 0 and gear.y == system.y and gear.x > system.right());
    const head = desks.side.child("menu").child("entries").child("head");
    try desk.click(head);
    try equal(@as(?shells.Group, null), desk.application.shell.opened);
}

test "each item of the menu opens its screen, its group open; the top bar has only its name, in its middle" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.home);
    for (groups) |group| {
        for (group[2]) |item| {
            try desk.visit(item[0]);
            try equal(item[0], desk.application.shell.screen);
            try equal(@as(?shells.Group, group[0]), desk.application.shell.opened);
            try centered(&desk);
        }
    }
    for (foot) |item| {
        try desk.click(desks.side.child("foot").child(@tagName(item[0])));
        try equal(item[0], desk.application.shell.screen);
        try equal(@as(?shells.Group, null), desk.application.shell.opened);
        try centered(&desk);
    }
    try desk.click(settings);
    try equal(Screen.settings, desk.application.shell.screen);
    try equal(@as(?shells.Group, null), desk.application.shell.opened);
    try centered(&desk);
}

/// The name of the screen alone in the top bar, in its middle.
fn centered(desk: *Desk) !void {
    const title = desk.rect(desks.bar.child("title"));
    const bar = desk.rect(desks.bar);
    try expect(title.w > 0);
    try expect(@abs((title.x + @divFloor(title.w, 2)) - (bar.x + @divFloor(bar.w, 2))) <= 1);
    for ([_][]const u8{ "period", "find", "action" }) |part| try equal(@as(i32, 0), desk.rect(desks.bar.child(part)).w);
}

test "Alt+Up and Alt+Down go through the screens of the menu, in its order, opening their groups; none past its ends" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.home);
    try desk.press(.up, .{ .alt = true });
    try equal(Screen.home, desk.application.shell.screen);
    for (groups) |group| {
        for (group[2]) |item| {
            try equal(item[0], desk.application.shell.screen);
            try equal(@as(?shells.Group, group[0]), desk.application.shell.opened);
            try desk.press(.down, .{ .alt = true });
        }
    }
    try equal(Screen.importing, desk.application.shell.screen);
    try desk.press(.up, .{ .alt = true });
    try equal(Screen.installments, desk.application.shell.screen);
    try desk.press(.up, .{});
    try equal(Screen.installments, desk.application.shell.screen);
    desk.application.shell.screen = .settings;
    try desk.press(.down, .{ .alt = true });
    try equal(Screen.settings, desk.application.shell.screen);
}

test "Alt+Left and Alt+Right move the period, by month or year; Extrato and Parcelamentos show the same month" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.statement);
    const start = desk.application.shell.period;
    try desk.press(.left, .{ .alt = true });

    const date = @import("domain/shared/date.zig");
    try equal(date.plus(start, -1), desk.application.shell.period);
    try desk.visit(.installments);
    try equal(date.plus(start, -1), desk.application.shell.period);
    try desk.press(.right, .{ .alt = true });
    try desk.press(.right, .{ .alt = true });
    try equal(date.plus(start, 1), desk.application.shell.period);
    try desk.visit(.statement);
    try equal(date.plus(start, 1), desk.application.shell.period);
    try desk.click(desks.tools.child("period").child("previous"));
    try equal(start, desk.application.shell.period);
    desk.application.shell.screen = .budget;
    try desk.press(.right, .{ .alt = true });
    try equal(date.plus(start, 12), desk.application.shell.period);
    desk.application.shell.screen = .projects;
    try desk.press(.left, .{ .alt = true });
    try equal(date.plus(start, 12), desk.application.shell.period);
}

test "the tools of each screen, at the top of its content" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.home);

    const screens = @import("infrastructure/ui/screens/screens.zig");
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

    const uis = @import("infrastructure/ui/toolkit/ui.zig");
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

test "a value of Evolução opens its transactions in the panel at the side, and so does one of Patrimônio" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.evolution);
    const grid = desks.content.child("screen").child("grid");
    try desk.click(grid.child("body").child("values").at(4).at(11));
    try expect(desk.rect(desks.content.child("screen").child("detail")).w > 0);
    desk.application.shell.screen = .net_worth;
    try desk.draw();
    try desk.draw();
    const main = desks.content.child("screen").child("main");
    try desk.click(main.child("grid").child("body").child("values").at(0).at(11));
    try expect(desk.application.screens.net_worth.memory != null);
}
