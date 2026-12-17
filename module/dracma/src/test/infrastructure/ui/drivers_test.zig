//! Os condutores arquiteturais da interface, testados para não mudarem sem querer: o quadro da tela (menu de largura
//! fixa, barra do título, conteúdo com o resto), tabelas e cartões que acompanham a janela, diálogos que guardam a
//! linha do erro, avisos por cima de tudo e valores sempre com 2 casas. Mudar um deles é decisão do protótipo.
const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const strings = std.testing.expectEqualStrings;

const desks = @import("support/desk.zig");
const Desk = desks.Desk;
const uis = @import("infrastructure/ui/toolkit/ui.zig");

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
