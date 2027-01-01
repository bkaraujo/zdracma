const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;

const uis = @import("infrastructure/ui/toolkit.zig").ui;
const lists = @import("infrastructure/ui/widgets.zig").list;
const tables = @import("infrastructure/ui/widgets.zig").table;
const fake = @import("support/fake.zig");
const screens = @import("support/screen.zig");
const Screen = screens.Screen;

fn listFrame(screen: *Screen, scroll: *lists.Scroll, count: usize) !lists.Range {
    try screen.begin();
    const range = try lists.begin(&screen.ui, &screen.theme, .{ .name = "list" }, scroll, .{ .count = count, .height = 10 }, .{});
    for (range.first..range.end) |index| _ = try screen.ui.leaf(.{ .index = index }, .{ .height = .{ .fixed = 10 } });
    try lists.end(&screen.ui);
    _ = try screen.end();
    return range;
}

test "a list describes only the rows in sight and scrolls with the wheel over it" {
    var screen: Screen = undefined;
    try screen.init(100, 35);
    defer screen.deinit();
    var scroll: lists.Scroll = .{};
    try equal(lists.Range{ .first = 0, .end = 4 }, try listFrame(&screen, &scroll, 100));
    try screen.feed(.{ .scroll = .{ 0, 25 } });
    try equal(lists.Range{ .first = 0, .end = 4 }, try listFrame(&screen, &scroll, 100));
    try screen.move(.{ 5, 5 });
    try screen.feed(.{ .scroll = .{ 0, 25 } });
    try equal(lists.Range{ .first = 2, .end = 6 }, try listFrame(&screen, &scroll, 100));
    try equal(@as(i32, 25), scroll.offset);
    try equal(@as(i32, -5), screen.rect(uis.Id.root.child("list").at(2)).y);
    try screen.feed(.{ .scroll = .{ 0, 100000 } });
    _ = try listFrame(&screen, &scroll, 100);
    try equal(@as(i32, 965), scroll.offset);
    try screen.move(.{ 500, 5 });
    try screen.feed(.{ .scroll = .{ 0, -100 } });
    _ = try listFrame(&screen, &scroll, 100);
    try equal(@as(i32, 965), scroll.offset);
    try equal(lists.Range{ .first = 0, .end = 2 }, try listFrame(&screen, &scroll, 2));
    try equal(@as(i32, 0), scroll.offset);
}

test "reveal scrolls the least to show a row" {
    var scroll: lists.Scroll = .{ .offset = 50 };
    const rows: lists.Rows = .{ .count = 100, .height = 10 };
    lists.reveal(&scroll, 2, rows, 30);
    try equal(@as(i32, 20), scroll.offset);
    lists.reveal(&scroll, 3, rows, 30);
    try equal(@as(i32, 20), scroll.offset);
    lists.reveal(&scroll, 9, rows, 30);
    try equal(@as(i32, 70), scroll.offset);
}

const columns = [_]tables.Column{
    .{ .title = "Data", .width = .{ .fixed = 80 } },
    .{ .title = "Descrição" },
    .{ .title = "Valor", .width = .{ .fixed = 80 }, .alignment = .right },
};

var table_canvas: fake.Canvas(320, 140, 320) = .{};

fn tableFrame(screen: *Screen, scroll: *lists.Scroll, chosen: *?usize) !void {
    try screen.begin();
    const ui = &screen.ui;
    const theme = &screen.theme;
    const range = try tables.begin(ui, theme, .{ .name = "table" }, &columns, scroll, 20);
    for (range.first..range.end) |index| {
        if ((try tables.row(ui, theme, index, chosen.* == index)).clicked) chosen.* = index;
        try tables.cell(ui, theme, &columns, 0, "15/12/2026");
        try tables.cell(ui, theme, &columns, 1, "Mercado");
        const color = if (index % 2 == 0) theme.palette.negative else theme.palette.positive;
        try tables.coloredCell(ui, theme, &columns, 2, if (index % 2 == 0) "-123,45" else "2.000,00", color);
        try tables.endRow(ui);
    }
    try tables.end(ui);
    _ = try screen.end();
}

test "a table: header, striped rows, one chosen by a click, one under the pointer" {
    var screen: Screen = undefined;
    try screen.init(320, 140);
    defer screen.deinit();
    var scroll: lists.Scroll = .{};
    var chosen: ?usize = null;
    try tableFrame(&screen, &scroll, &chosen);
    const rows = uis.Id.root.child("table").child("rows").child("rows");
    try screen.press(screen.at(rows.at(1), 10));
    try tableFrame(&screen, &scroll, &chosen);
    try screen.release(screen.at(rows.at(1), 10));
    try tableFrame(&screen, &scroll, &chosen);
    try screen.move(screen.at(rows.at(2), 10));
    try tableFrame(&screen, &scroll, &chosen);
    try equal(@as(?usize, 1), chosen);
    try tableFrame(&screen, &scroll, &chosen);
    try screen.check("widgets_table", table_canvas.surface());
}

fn tabsFrame(screen: *Screen, chosen: *usize) !bool {
    try screen.begin();

    const tab_bars = @import("infrastructure/ui/widgets.zig").tabs;
    const changed = try tab_bars.tabs(&screen.ui, &screen.theme, .{ .name = "tabs" }, &.{ "Contas", "Extrato", "Orçamento" }, chosen);
    _ = try screen.end();
    return changed;
}

test "tabs: a click chooses; Left and Right move the choice and the focus with it" {
    var screen: Screen = undefined;
    try screen.init(320, 40);
    defer screen.deinit();
    var chosen: usize = 0;
    try expect(!try tabsFrame(&screen, &chosen));
    const bar = uis.Id.root.child("tabs");
    try screen.move(screen.at(bar.at(1), 4));
    try screen.press(screen.at(bar.at(1), 4));
    _ = try tabsFrame(&screen, &chosen);
    try screen.release(screen.at(bar.at(1), 4));
    try expect(try tabsFrame(&screen, &chosen));
    try equal(@as(usize, 1), chosen);
    try equal(bar.at(1), screen.ui.focus);
    try screen.key(.right, .{});
    try expect(try tabsFrame(&screen, &chosen));
    try equal(@as(usize, 2), chosen);
    try equal(bar.at(2), screen.ui.focus);
    try screen.key(.right, .{});
    try expect(!try tabsFrame(&screen, &chosen));
    try screen.key(.left, .{});
    try screen.key(.left, .{});
    _ = try tabsFrame(&screen, &chosen);
    try screen.key(.left, .{});
    try screen.key(.left, .{});
    _ = try tabsFrame(&screen, &chosen);
    try equal(@as(usize, 0), chosen);
    screen.ui.focus = uis.nobody;
    chosen = 2;
    try screen.move(screen.at(bar.at(0), 4));
    try screen.press(screen.at(bar.at(0), 4));
    _ = try tabsFrame(&screen, &chosen);
    try screen.feed(.leave);
    try screen.release(.{ 1000, 1000 });
    _ = try tabsFrame(&screen, &chosen);
    try equal(@as(usize, 2), chosen);
}

var dialog_canvas: fake.Canvas(320, 200, 320) = .{};

/// The screen has a button under the dialog; true when the dialog asked to close.
fn dialogFrame(screen: *Screen, open: bool) !bool {
    try screen.begin();
    const ui = &screen.ui;
    const theme = &screen.theme;

    const buttons = @import("infrastructure/ui/widgets.zig").button;
    _ = try buttons.button(ui, theme, .{ .name = "under" }, "Por baixo", .{});
    var closing = false;

    const dialogs = @import("infrastructure/ui/widgets.zig").dialog;
    if (open) {
        closing = try dialogs.begin(ui, theme, .{ .name = "dialog" }, "Excluir lançamento?", 240);
        try dialogs.foot(ui);
        try dialogs.actions(ui, theme);
        _ = try buttons.button(ui, theme, .{ .name = "no" }, "Cancelar", .{});
        _ = try buttons.button(ui, theme, .{ .name = "yes" }, "Excluir", .{ .kind = .primary });
        try screen.ui.close();
        try dialogs.end(ui);
    }
    _ = try screen.end();
    return closing;
}

test "a dialog dims the screen, keeps Tab inside and asks to close on Escape or a click outside it" {
    var screen: Screen = undefined;
    try screen.init(320, 200);
    defer screen.deinit();
    _ = try dialogFrame(&screen, true);
    try screen.key(.tab, .{});
    _ = try dialogFrame(&screen, true);
    const actions = uis.Id.root.child("dialog").child("card").child("actions");
    try equal(actions.child("no"), screen.ui.focus);
    try screen.key(.tab, .{ .shift = true });
    _ = try dialogFrame(&screen, true);
    try equal(actions.child("yes"), screen.ui.focus);
    try screen.check("widgets_dialog", dialog_canvas.surface());
    const card = uis.Id.root.child("dialog").child("card");
    try screen.press(screen.at(card, 4));
    try expect(!try dialogFrame(&screen, true));
    try screen.release(screen.at(card, 4));
    try expect(!try dialogFrame(&screen, true));
    try screen.press(.{ 2, 2 });
    try expect(!try dialogFrame(&screen, true));
    try screen.release(.{ 2, 2 });
    try expect(try dialogFrame(&screen, true));
    try screen.key(.escape, .{});
    try expect(try dialogFrame(&screen, true));
    try expect(!try dialogFrame(&screen, false));
}

test "a grid whose columns fit has no bar to scroll them" {
    const grids = @import("infrastructure/ui/widgets.zig").grid;
    var screen: Screen = undefined;
    try screen.init(600, 200);
    defer screen.deinit();
    var scroll: grids.Scroll = .{};
    const rows = [_]grids.Row{.{ .name = "a", .cells = &.{.{ .text = "1" }} }};
    for (0..2) |_| {
        try screen.begin();
        var toggled: ?usize = null;
        _ = try grids.grid(&screen.ui, &screen.theme, .{ .name = "grid" }, &scroll, .{ .head = "x", .toggled = &toggled, .titles = &.{"y"} }, &rows);
        _ = try screen.end();
    }
    try equal(@as(i32, 0), screen.rect(uis.Id.root.child("grid").child("track")).w);
}

test "a figure takes the largest type that fits its card, and the card asks for another frame until it has a width" {
    const cards = @import("infrastructure/ui/widgets.zig").card;
    const texts = @import("infrastructure/ui/widgets.zig").text;
    const card = uis.Id.root.child("card");
    for ([_]struct { i32, texts.Kind }{ .{ 400, .heading }, .{ 130, .title }, .{ 105, .strong }, .{ 60, .tag } }) |each| {
        var screen: Screen = undefined;
        try screen.init(each[0], 200);
        defer screen.deinit();
        for ([_]bool{ true, false }) |unmeasured| {
            try screen.begin();
            try cards.stat(&screen.ui, &screen.theme, .{ .name = "card" }, .{ .label = "Ativo", .value = "560.705,39" });
            _ = try screen.end();
            try equal(unmeasured, screen.ui.unmeasured);
        }
        const expected = try screen.ui.measure("560.705,39", texts.styleOf(&screen.ui, &screen.theme, each[1]));
        const highest = try screen.ui.measure("560.705,39", texts.styleOf(&screen.ui, &screen.theme, .heading));
        try equal(expected[1], screen.rect(card.child("figure").child("value")).h);
        try equal(highest[1], screen.rect(card.child("figure")).h);
    }
}

test "a window in another size asks for another frame" {
    var screen: Screen = undefined;
    try screen.init(100, 100);
    defer screen.deinit();
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const areas = [_]struct { i32, u16, bool }{ .{ 100, 120, false }, .{ 100, 120, false }, .{ 200, 120, true }, .{ 200, 180, true }, .{ 200, 180, false } };
    for (areas) |each| {
        try screen.ui.begin(arena.allocator(), .{ .x = 0, .y = 0, .w = each[0], .h = 100 }, each[1]);
        try equal(each[2], screen.ui.unmeasured);
        _ = try screen.end();
    }
}

test "a label that yields, a link and a box to check are cut where they do not fit, and no wider than their text" {
    const texts = @import("infrastructure/ui/widgets.zig").text;
    const buttons = @import("infrastructure/ui/widgets.zig").button;
    const words = "Despesas do mês";
    for ([_]i32{ 400, 60 }) |wide| {
        var screen: Screen = undefined;
        try screen.init(wide, 100);
        defer screen.deinit();
        const ui = &screen.ui;
        var on = false;
        try screen.begin();
        _ = try ui.open(.{ .name = "row" }, .{ .axis = .row, .width = .{ .grow = 1 } });
        try texts.label(ui, &screen.theme, .{ .name = "label" }, words, .{ .yields = true });
        try ui.close();
        try expect(!try buttons.cutLink(ui, &screen.theme, .{ .name = "link" }, words));
        try expect(!try buttons.checkboxOf(ui, &screen.theme, .{ .name = "check" }, &on, .{ .text = words, .width = .{ .grow = 1 } }));
        _ = try screen.end();
        const long = (try ui.measure(words, texts.styleOf(ui, &screen.theme, .body)))[0];
        try equal(@min(long, wide), screen.rect(uis.Id.root.child("row").child("label")).w);
        try expect(screen.rect(uis.Id.root.child("link").child("text")).w <= wide);
        // Beside the box, 18 wide, and the gap of 8.
        try equal(@min(long, wide - 26), screen.rect(uis.Id.root.child("check").child("label")).w);
    }
}

test "a grid scrolled to the end asks for another frame until it has a size, and then shows its last columns" {
    const grids = @import("infrastructure/ui/widgets.zig").grid;
    var screen: Screen = undefined;
    try screen.init(600, 200);
    defer screen.deinit();
    var scroll: grids.Scroll = .{ .left = 1 << 30 };
    const cells: [6]grids.Cell = @splat(.{ .text = "1" });
    const rows = [_]grids.Row{.{ .name = "a", .cells = &cells }};
    for ([_]bool{ true, false }) |unmeasured| {
        try screen.begin();
        var toggled: ?usize = null;
        _ = try grids.grid(&screen.ui, &screen.theme, .{ .name = "grid" }, &scroll, .{ .head = "x", .toggled = &toggled, .titles = &@as([6][]const u8, @splat("y")) }, &rows);
        _ = try screen.end();
        try equal(unmeasured, screen.ui.unmeasured);
    }
    // Six columns of 104 in the 380 beside the names.
    try equal(@as(i32, 6 * 104 - 380), scroll.left);
}
