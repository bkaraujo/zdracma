//! A list of the accounts to choose one, indented under their groups: the group of a new account, where the
//! entries of a deleted one go, the accounts of an entry.
const std = @import("std");
const ids = @import("domain/id.zig");
const uis = @import("ui/ui.zig");
const themes = @import("ui/theme.zig");
const lists = @import("ui/widgets/list.zig");
const tables = @import("ui/widgets/table.zig");
const texts = @import("ui/widgets/text.zig");
const Context = @import("app/screens/context.zig").Context;
const Ui = uis.Ui;
const Id = ids.Id;

pub const List = struct { scroll: lists.Scroll = .{} };

/// The account clicked on this frame.
// parameters: 6
pub fn list(ui: *Ui, theme: *const themes.Theme, key: uis.Key, context: *const Context, state: *List, chosen: ?Id) !?Id {
    const chart = context.chart();
    const all = try chart.ordered(context.scratch, try chart.rootIds(context.scratch));
    const rows: lists.Rows = .{ .count = all.len, .height = ui.px(theme.row) };
    const range = try lists.begin(ui, theme, key, &state.scroll, rows, .{ .height = .{ .fixed = ui.px(200) } });
    var clicked: ?Id = null;
    for (all[range.first..range.end], range.first..) |id, index| {
        const same = if (chosen) |found| ids.eql(found, id) else false;
        if ((try tables.row(ui, theme, index, same)).clicked) clicked = id;
        const text = try indented(context, id);
        try texts.label(ui, theme, .{ .name = "name" }, text, .{ .width = .{ .grow = 1 } });
        try tables.endRow(ui);
    }
    try lists.end(ui);
    return clicked;
}

/// The name after two spaces for each group above it.
pub fn indented(context: *const Context, id: Id) ![]const u8 {
    const depth = depthOf(context, id);
    const text = try context.scratch.alloc(u8, depth * 4 + context.name(id).len);
    @memset(text[0 .. depth * 4], ' ');
    @memcpy(text[depth * 4 ..], context.name(id));
    return text;
}

pub fn depthOf(context: *const Context, id: Id) usize {
    const chart = context.chart();
    var depth: usize = 0;
    var account = chart.get(id);
    while (chart.parentOf(account)) |parent| : (depth += 1) account = parent;
    return depth;
}
