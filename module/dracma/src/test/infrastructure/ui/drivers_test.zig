//! Os condutores arquiteturais da interface, testados para não mudarem sem querer: o quadro da tela (menu de largura
//! fixa, barra do título, conteúdo com o resto), tabelas e cartões que acompanham a janela, diálogos e formulários que
//! guardam a linha do erro, recusas fora de formulário como aviso (a tela não se mexe), avisos por cima de tudo e valores
//! sempre com 2 casas. Mudar um deles é decisão do protótipo.
const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const strings = std.testing.expectEqualStrings;

const uis = @import("infrastructure/ui/toolkit/ui.zig");
const desks = @import("support/desk.zig");
const Desk = desks.Desk;

const screen = desks.content.child("screen");

test "the frame: the menu keeps its width, the top bar its height, the content takes the rest of the window" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.statement);

    const themes = @import("infrastructure/ui/toolkit/theme.zig");
    for ([_][2]i32{ .{ 1280, 800 }, .{ 1600, 900 }, .{ 1024, 700 } }) |size| {
        desk.size = size;
        try desk.draw();
        try desk.draw();
        try equal(themes.light.layout.sidebar, desk.rect(desks.side).w);
        try equal(size[1], desk.rect(desks.side).h);
        try expect(desk.rect(desks.bar).h >= themes.light.layout.topbar);
        const content = desk.rect(desks.content);
        try equal(size[0], content.x + content.w);
        try equal(size[1], content.y + content.h);
    }
}

test "tables and the cards of figures follow the window's width; the cards of a row are the same size" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.statement);
    const main = screen.child("columns").child("main");
    const narrow = desk.rect(main.child("entries")).w;
    desk.size = .{ 1600, 800 };
    try desk.draw();
    try desk.draw();
    try equal(narrow + 320, desk.rect(main.child("entries")).w);
    const first = desk.rect(main.child("figures").child("opening"));
    for ([_][]const u8{ "in", "out", "closing" }) |name| {
        const card = desk.rect(main.child("figures").child(name));
        try equal(first.h, card.h);
        try expect(@abs(first.w - card.w) <= 1);
    }
}

test "a dialog keeps its size when what was refused shows" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.chart);
    const form = uis.Id.root.child("account").child("card");
    try desk.click(desks.tools.child("action"));
    const before = desk.rect(form);
    try desk.click(form.child("actions").child("save"));
    try expect(desk.application.screens.chart.form.said.len > 0);
    const after = desk.rect(form);
    try equal(before.h, after.h);
    try equal(before.y, after.y);
}

test "a form keeps its size when what was refused shows: the line is there before" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.importing);
    const file = screen.child("file");
    const card = desk.rect(file);
    const read = desk.rect(file.child("read"));
    try desk.application.screens.importing.path.set("nowhere.csv");
    try desk.click(file.child("read"));
    try expect(desk.application.screens.importing.said.len > 0);
    try desk.draw();
    try equal(card, desk.rect(file));
    try equal(read, desk.rect(file.child("read")));
}

test "a screen keeps its layout when it refuses outside a form: the refusal is a notice over the window" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.chart);
    const accounts = screen.child("tree").child("accounts");
    const before = desk.rect(accounts);
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const book = &desk.application.book.?;

    const contexts = @import("infrastructure/ui/screens/context.zig");
    const period = desk.application.shell.period;
    var context: contexts.Context = .{ .book = book, .scratch = arena.allocator(), .period = period, .today = desk.application.today };
    context.catalog = desk.application.catalog;
    context.notices = &desk.application.preferences.toasts;

    const samples = @import("infrastructure/ui/shell/sample.zig");
    try desk.application.screens.chart.freeze(&context, samples.rootOf(&book.ledger().chart, .asset), true);
    try desk.draw();
    try expect(desk.rect(uis.Id.root.child("toasts").at(0)).w > 0);
    try equal(before, desk.rect(accounts));
}

test "Orçamento keeps its grid where it is when what was refused shows: the line is there before" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.budget);
    const grid = screen.child("grid");
    const before = desk.rect(grid);
    try expect(desk.rect(screen.child("said")).h > 0);
    try desk.click(grid.child("body").child("values").at(0).at(0));
    try expect(desk.application.screens.budget.said.len > 0);
    try desk.draw();
    try equal(before, desk.rect(grid));
}

test "the notices show over a dialog, described after it" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.chart);
    try desk.click(desks.tools.child("action"));
    desk.application.preferences.toasts.push("Conta criada", 0);
    try desk.draw();
    try expect(desk.rect(uis.Id.root.child("toasts").at(0)).w > 0);
    try expect(desk.rect(uis.Id.root.child("account").child("card")).w > 0);
    const seen = &desk.application.ui.seen;
    try expect(seen.get(uis.Id.root.child("toasts")).? > seen.get(uis.Id.root.child("account")).?);
}

test "money and percents always with 2 places" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();

    const contexts = @import("infrastructure/ui/screens/context.zig");
    try strings("0,50", try contexts.cents(a, 50));
    try strings("-1.000,00", try contexts.cents(a, -100_000));
    try strings("49,50%", try contexts.percent(a, 4950, 10_000));
    try strings("100,00%", try contexts.percent(a, 1, 1));
}
