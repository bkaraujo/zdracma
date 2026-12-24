const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;

const uis = @import("infrastructure/ui/toolkit/ui.zig");
const dropdowns = @import("infrastructure/ui/widgets/dropdown.zig");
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

var canvas: fake.Canvas(320, 360, 320) = .{};

/// What a frame did: opened the list, and the option picked.
const Frame = struct { opened: bool, picked: ?usize, dismissed: bool };

fn frame(screen: *Screen, state: *Dropdown, chosen: ?usize) !Frame {
    try screen.begin();
    const ui = &screen.ui;
    const theme = &screen.theme;
    const dismissed = dropdowns.dismiss(ui, state);
    _ = try ui.open(.{ .name = "box" }, .{ .width = .{ .fixed = 200 }, .padding = .all(8) });
    const shown: dropdowns.Shown = .{ .chosen = chosen, .options = &options, .placeholder = "Escolha o grupo" };
    const opened = try dropdowns.field(ui, theme, .{ .name = "field" }, state, shown);
    try ui.close();
    const picked = try dropdowns.popup(ui, theme, .{ .name = "list" }, state, .{ .options = &options, .none = "Nenhuma" });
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
    try equal(@as(?usize, 3), (try click(&screen, &state, rows.at(3))).picked);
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
