const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;

const uis = @import("infrastructure/ui/toolkit.zig").ui;
const dropdowns = @import("infrastructure/ui/widgets.zig").dropdown;
const Dropdown = dropdowns.Dropdown;
const fake = @import("support/fake.zig");
const screens = @import("support/screen.zig");
const Screen = screens.Screen;

const options = [_]dropdowns.Option{
    .{ .text = "Despesas" },         .{ .text = "Moradia", .depth = 1 }, .{ .text = "Aluguel", .depth = 2 },
    .{ .text = "Mercado", .depth = 1 }, .{ .text = "Saúde", .depth = 1 },  .{ .text = "Plano de saúde", .depth = 2 },
    .{ .text = "Lazer", .depth = 1 },   .{ .text = "Jogos", .depth = 2 },   .{ .text = "Viagens", .depth = 2 },
    .{ .text = "Receitas" },
};

const field = uis.Id.root.child("box").child("field");
const filter = uis.Id.root.child("list").child("box").child("filter");
const rows = uis.Id.root.child("list").child("box").child("options");
/// Beside the scroll bar, while there are more options than fit.
const long = rows.child("rows");

/// The same options as a tree where only the third level may be picked.
const tree = levels: {
    var made = options;
    for (&made) |*option| option.pickable = option.depth == 2;
    break :levels made;
};

var canvas: fake.Canvas(320, 360, 320) = .{};

/// What a frame did: opened the list, and the option picked.
const Frame = struct { opened: bool, picked: ?usize, dismissed: bool };

fn frame(screen: *Screen, state: *Dropdown, chosen: ?usize) !Frame {
    return offered(screen, state, chosen, .{ .options = &options, .none = "Nenhuma" });
}

fn leveled(screen: *Screen, state: *Dropdown, chosen: ?usize) !Frame {
    return offered(screen, state, chosen, .{ .options = &tree, .none = "Nenhuma", .levels = true });
}

fn offered(screen: *Screen, state: *Dropdown, chosen: ?usize, offer: dropdowns.Offer) !Frame {
    try screen.begin();
    const ui = &screen.ui;
    const theme = &screen.theme;
    const dismissed = dropdowns.dismiss(ui, state);
    _ = try ui.open(.{ .name = "box" }, .{ .width = .{ .fixed = 200 }, .padding = .all(8) });
    const shown: dropdowns.Shown = .{ .chosen = chosen, .options = offer.options, .placeholder = "Escolha o grupo" };
    const opened = try dropdowns.field(ui, theme, .{ .name = "field" }, state, shown);
    try ui.close();
    const picked = try dropdowns.popup(ui, theme, .{ .name = "list" }, state, offer);
    _ = try screen.end();
    return .{ .opened = opened, .picked = picked, .dismissed = dismissed };
}

fn click(screen: *Screen, state: *Dropdown, id: uis.Id) !Frame {
    try screen.press(screen.at(id, 4));
    _ = try frame(screen, state, null);
    try screen.release(screen.at(id, 4));
    return frame(screen, state, null);
}

fn begin(screen: *Screen, state: *Dropdown) !void {
    try screen.init(320, 360);
    state.* = .init(std.testing.allocator);
    _ = try frame(screen, state, null);
}

test "a dropdown opens on a click with its filter taking the keys; the arrows and Enter pick, the focus goes back" {
    var screen: Screen = undefined;
    var state: Dropdown = undefined;
    try begin(&screen, &state);
    defer screen.deinit();
    defer state.deinit();
    try expect((try click(&screen, &state, field)).opened);
    _ = try frame(&screen, &state, null);
    try equal(filter, screen.ui.focus);
    try equal(@as(i32, 0), screen.rect(rows.child("none")).w);
    try screen.check("widgets_dropdown", canvas.surface());
    try screen.key(.down, .{});
    _ = try frame(&screen, &state, null);
    try screen.key(.down, .{});
    _ = try frame(&screen, &state, null);
    try screen.key(.up, .{});
    _ = try frame(&screen, &state, null);
    try equal(@as(usize, 1), state.cursor);
    try screen.key(.enter, .{});
    try equal(@as(?usize, 1), (try frame(&screen, &state, null)).picked);
    try expect(!state.open);
    _ = try frame(&screen, &state, 1);
    try equal(field, screen.ui.focus);
}

test "a dropdown filters as it is typed; Enter takes the first shown, or nothing when none is" {
    var screen: Screen = undefined;
    var state: Dropdown = undefined;
    try begin(&screen, &state);
    defer screen.deinit();
    defer state.deinit();
    _ = try click(&screen, &state, field);
    try screen.feed(.{ .text = " sAude" });
    _ = try frame(&screen, &state, null);
    try expect(screen.rect(rows.at(1)).w > 0);
    try equal(@as(i32, 0), screen.rect(rows.at(2)).w);
    try screen.key(.enter, .{});
    try equal(@as(?usize, 4), (try frame(&screen, &state, null)).picked);
    try screen.key(.down, .{});
    try expect((try frame(&screen, &state, 4)).opened);
    try equal(@as(usize, 4), state.cursor);
    try equal(@as(usize, 0), state.filter.slice().len);
    _ = try frame(&screen, &state, 4);
    try screen.feed(.{ .text = "zzz" });
    _ = try frame(&screen, &state, 4);
    try expect(screen.rect(rows.child("none")).w > 0);
    try screen.key(.down, .{});
    try screen.key(.enter, .{});
    try equal(@as(?usize, null), (try frame(&screen, &state, 4)).picked);
    try expect(state.open);
}

test "a dropdown picks by a click; Escape, a click outside or Tab closes it" {
    var screen: Screen = undefined;
    var state: Dropdown = undefined;
    try begin(&screen, &state);
    defer screen.deinit();
    defer state.deinit();
    _ = try click(&screen, &state, field);
    _ = try frame(&screen, &state, null);
    try equal(@as(?usize, 3), (try click(&screen, &state, long.at(3))).picked);
    try expect(!(try frame(&screen, &state, 3)).dismissed);
    try screen.key(.enter, .{});
    try expect((try frame(&screen, &state, 3)).opened);
    try expect(!(try frame(&screen, &state, 3)).dismissed);
    try screen.key(.escape, .{});
    try expect((try frame(&screen, &state, 3)).dismissed);
    try expect(!state.open);
    _ = try click(&screen, &state, field);
    _ = try frame(&screen, &state, null);
    try screen.press(.{ 300, 340 });
    _ = try frame(&screen, &state, null);
    try screen.release(.{ 300, 340 });
    _ = try frame(&screen, &state, null);
    try expect(!state.open);
    _ = try click(&screen, &state, field);
    _ = try frame(&screen, &state, null);
    try screen.key(.tab, .{});
    _ = try frame(&screen, &state, null);
    _ = try frame(&screen, &state, null);
    try expect(!state.open);
}

/// Opens the list of levels with `text` typed, once `chosen` is what the field shows.
fn typedIn(screen: *Screen, state: *Dropdown, chosen: ?usize, text: []const u8) !void {
    state.reset();
    state.open = true;
    state.fresh = true;
    state.cursor = chosen orelse 0;
    _ = try leveled(screen, state, chosen);
    if (text.len > 0) try screen.feed(.{ .text = text });
    _ = try leveled(screen, state, chosen);
    _ = try leveled(screen, state, chosen);
}

test "a list of levels: the arrows go over the groups, which can't be picked; what is typed keeps the groups over it" {
    var screen: Screen = undefined;
    var state: Dropdown = undefined;
    try begin(&screen, &state);
    defer screen.deinit();
    defer state.deinit();
    try typedIn(&screen, &state, null, "");
    try equal(@as(usize, 2), state.cursor);
    try screen.key(.up, .{});
    _ = try leveled(&screen, &state, null);
    try equal(@as(usize, 2), state.cursor);
    try screen.key(.down, .{});
    _ = try leveled(&screen, &state, null);
    try equal(@as(usize, 5), state.cursor);
    try screen.key(.up, .{});
    _ = try leveled(&screen, &state, null);
    try equal(@as(usize, 2), state.cursor);
    try screen.check("widgets_dropdown_levels", canvas.surface());

    // Receitas, the last, can't be picked: the one before it that can.
    try typedIn(&screen, &state, 9, "");
    try equal(@as(usize, 8), state.cursor);
    try screen.key(.down, .{});
    _ = try leveled(&screen, &state, 9);
    try equal(@as(usize, 8), state.cursor);

    // Despesas › Saúde › Plano de saúde.
    try typedIn(&screen, &state, null, "PLANO");
    try expect(screen.rect(rows.at(2)).w > 0);
    try equal(@as(i32, 0), screen.rect(rows.at(3)).w);
    try screen.key(.enter, .{});
    try equal(@as(?usize, 5), (try leveled(&screen, &state, null)).picked);

    // A group found brings what is under it.
    try typedIn(&screen, &state, null, "lazer");
    try expect(screen.rect(rows.at(3)).w > 0);
    try screen.key(.enter, .{});
    try equal(@as(?usize, 7), (try leveled(&screen, &state, null)).picked);
}

test "a list of levels stays open when a group is clicked or entered, the filter keeping the keys" {
    var screen: Screen = undefined;
    var state: Dropdown = undefined;
    try begin(&screen, &state);
    defer screen.deinit();
    defer state.deinit();
    try typedIn(&screen, &state, null, "mercado");
    try screen.key(.enter, .{});
    try equal(@as(?usize, null), (try leveled(&screen, &state, null)).picked);
    try screen.press(screen.at(rows.at(1), 4));
    _ = try leveled(&screen, &state, null);
    try screen.release(screen.at(rows.at(1), 4));
    try equal(@as(?usize, null), (try leveled(&screen, &state, null)).picked);
    _ = try leveled(&screen, &state, null);
    try expect(state.open);
    try equal(filter, screen.ui.focus);
}

test "a dropdown closes when the keyboard goes to another part, which keeps it" {
    var screen: Screen = undefined;
    var state: Dropdown = undefined;
    try begin(&screen, &state);
    defer screen.deinit();
    defer state.deinit();
    _ = try click(&screen, &state, field);
    _ = try frame(&screen, &state, null);
    screen.ui.focus = field;
    _ = try frame(&screen, &state, null);
    try expect(!state.open);
    try equal(field, screen.ui.focus);
}

test "the wheel and the bar of a list move it, and it stays where they leave it" {
    var screen: Screen = undefined;
    var state: Dropdown = undefined;
    try begin(&screen, &state);
    defer screen.deinit();
    defer state.deinit();
    _ = try click(&screen, &state, field);
    _ = try frame(&screen, &state, null);
    try screen.move(screen.at(long.at(3), 4));
    try screen.feed(.{ .scroll = .{ 0, 500 } });
    _ = try frame(&screen, &state, null);
    const bottom = state.scroll.offset;
    try expect(bottom > 0);
    _ = try frame(&screen, &state, null);
    try equal(bottom, state.scroll.offset);

    const track = screen.rect(rows.child("bar").child("track"));
    try screen.press(.{ track.x + 2, track.y + 2 });
    _ = try frame(&screen, &state, null);
    try screen.release(.{ track.x + 2, track.y + 2 });
    _ = try frame(&screen, &state, null);
    try equal(@as(i32, 0), state.scroll.offset);
    try expect(state.open);
    try equal(filter, screen.ui.focus);
}

test "a dropdown's list stays on the screen, and opens at its top when the field is not known yet" {
    var screen: Screen = undefined;
    var state: Dropdown = undefined;
    try screen.init(320, 120);
    defer screen.deinit();
    state = .init(std.testing.allocator);
    defer state.deinit();
    state.open = true;
    _ = try frame(&screen, &state, null);
    try equal(@as(i32, 0), screen.rect(uis.Id.root.child("list").child("box")).y);
}
