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

/// What is described last in the dialog of a new entry.
const entry = uis.Id.root.child("entry").child("card");

/// The card in the window, and its title and foot in the card.
fn expectWhole(desk: *const Desk, card: uis.Id) !void {
    const rect = desk.rect(card);
    try expect(rect.y >= 0 and rect.y + rect.h <= desk.size[1]);
    for ([_][]const u8{ "title", "said", "actions" }) |name| {
        const part = desk.rect(card.child(name));
        try expect(part.h > 0 and part.y >= rect.y and part.y + part.h <= rect.y + rect.h);
    }
    try expect(desk.rect(card.child("body")).y >= desk.rect(card.child("title")).bottom());
    try expect(desk.rect(card.child("body")).bottom() <= desk.rect(card.child("said")).y);
}

/// The wheel, `by` pixels, with the pointer at the middle of `part`.
fn wheel(desk: *Desk, part: uis.Id, by: i32) !void {
    const rect = desk.rect(part);
    try desk.event(.{ .pointer_motion = .{ .x = rect.x + @divFloor(rect.w, 2), .y = rect.y + @divFloor(rect.h, 2) } });
    try desk.event(.{ .scroll = .{ .dy = by * 64 } });
    try desk.draw();
}

fn within(desk: *const Desk, part: uis.Id, body: uis.Id) bool {
    const rect = desk.rect(part);
    return rect.y >= desk.rect(body).y and rect.bottom() <= desk.rect(body).bottom();
}

test "a dialog taller than the window fits it: its middle scrolls, the title, the refusal and the buttons stay" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.statement);
    try desk.click(desks.tools.child("action"));
    const whole = desk.rect(entry);
    try expect(whole.h > 720);
    for ([_][2]i32{ .{ 1280, 720 }, .{ 960, 540 }, .{ 960, 300 } }) |size| {
        desk.size = size;
        try desk.draw();
        try desk.draw();
        try expectWhole(&desk, entry);
    }
    desk.size = .{ 960, 540 };
    try desk.draw();
    const body = entry.child("body");
    try expect(!within(&desk, entry.child("realized"), body));
    try wheel(&desk, entry.child("description"), 5000);
    try expect(within(&desk, entry.child("realized"), body));
    // A list in it takes the wheel over it.
    const list = entry.child("sides").at(0).child("list");
    const before = desk.rect(list);
    try wheel(&desk, list, 40);
    try expect(desk.application.screens.statement.entry.lists[0].scroll.offset > 0);
    try equal(before, desk.rect(list));
    // The buttons work, and what they refuse moves nothing.
    try desk.click(entry.child("actions").child("save"));
    try expect(desk.application.screens.statement.entry.said.len > 0);
    try equal(before, desk.rect(list));
    // With room again, it is as it was.
    desk.size = .{ desks.width, desks.height };
    try desk.draw();
    try equal(whole, desk.rect(entry));
}

test "Tab brings the part it goes to into sight, down and up; the calendar opens over the dialog scrolled" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.statement);
    desk.size = .{ 960, 540 };
    try desk.draw();
    try desk.click(desks.tools.child("action"));
    const body = entry.child("body");
    try desk.click(entry.child("description"));
    const ui = &desk.application.ui;
    while (ui.focus != entry.child("realized")) {
        try desk.key(.tab);
        try expect(within(&desk, ui.focus, body));
    }
    try expect(!within(&desk, entry.child("description"), body));
    // The foot is out of what scrolls.
    const still = desk.rect(entry.child("realized"));
    try desk.key(.tab);
    try equal(entry.child("actions").child("cancel"), ui.focus);
    try equal(still, desk.rect(entry.child("realized")));
    const day = entry.child("figures").child("day_column").child("day");
    while (ui.focus != day) {
        try desk.press(.tab, .{ .shift = true });
    }
    try expect(within(&desk, day, body));
    try desk.key(.enter);
    const calendar = uis.Id.root.child("calendar").child("card");
    try expect(desk.rect(calendar).h > 0 and desk.rect(calendar).bottom() <= 540);
    try desk.key(.escape);
    try equal(@as(i32, 0), desk.rect(calendar).h);
    try expect(desk.rect(entry).h > 0);
}

test "the list of a dropdown opens at its field in a dialog that scrolled" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.chart);
    desk.size = .{ 960, 260 };
    try desk.draw();
    try desk.click(desks.tools.child("action"));
    const form = uis.Id.root.child("account").child("card");
    try expectWhole(&desk, form);
    try wheel(&desk, form.child("name"), 5000);
    const field = form.child("choices").child("type").child("field");
    try expect(within(&desk, field, form.child("body")));
    try desk.click(field);
    const box = uis.Id.root.child("account").child("type_list").child("box");
    try equal(desk.rect(field).x, desk.rect(box).x);
    try expect(desk.application.screens.chart.form.kinds.open);
    try desk.key(.escape);
    try expect(!desk.application.screens.chart.form.kinds.open and desk.application.screens.chart.form.open);
}

test "in a low window the menu scrolls between the brand and the theme, which stay in sight" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.statement);
    const footer = desks.side.child("footer");
    const last = desks.side.child("foot").child("gallery");
    const gap = desk.rect(footer).y - desk.rect(last).bottom();
    desk.size = .{ 960, 384 };
    try desk.draw();
    try desk.draw();
    const body = desks.side.child("body");
    try expect(desk.rect(footer).bottom() <= 384 and desk.rect(footer).y >= desk.rect(body).bottom());
    try expect(desk.rect(body).y >= desk.rect(desks.side.child("brand")).bottom());
    try expect(!within(&desk, last, body));
    try wheel(&desk, desks.side.child("menu").child("reports"), 5000);
    try expect(within(&desk, last, body));
    try desk.click(last);
    try equal(.gallery, desk.application.shell.screen);
    // With room, the foot of the menu is at the bottom again.
    desk.size = .{ desks.width, desks.height };
    try desk.draw();
    try equal(gap, desk.rect(footer).y - desk.rect(last).bottom());
}

test "in a low window the groups of Projetos scroll under the search, which stays in sight" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.projects);
    const aside = screen.child("body").child("aside");
    const shelf = aside.child("shelf").child("toggle");
    const whole = desk.rect(aside);
    desk.size = .{ 960, 320 };
    try desk.draw();
    try desk.draw();
    try expect(desk.rect(aside).bottom() <= 320);
    const body = aside.child("body");
    try expect(!within(&desk, shelf, body));
    try wheel(&desk, aside.child("groups").at(0).child("toggle"), 5000);
    try expect(within(&desk, shelf, body));
    try expect(desk.rect(aside.child("search")).bottom() <= desk.rect(body).y);
    try desk.click(shelf);
    try expect(desk.application.screens.projects.shelf);
    try desk.click(shelf);
    desk.size = .{ desks.width, desks.height };
    try desk.draw();
    try equal(whole, desk.rect(aside));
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
