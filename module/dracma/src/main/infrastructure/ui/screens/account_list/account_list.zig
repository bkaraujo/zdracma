//! The functions of `screens/account_list`; the types name the ones that are their methods.
const std = @import("std");

const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const types = @import("infrastructure/ui/screens/account_list/types.zig");
const List = types.List;
const Offer = types.Offer;
const Context = @import("infrastructure/ui/screens/context.zig").Context;
const themes = @import("infrastructure/ui/toolkit.zig").theme;
const uis = @import("infrastructure/ui/toolkit.zig").ui;
const Ui = uis.Ui;

pub fn init(gpa: std.mem.Allocator) List {
    return .{ .filter = .init(gpa) };
}

pub fn deinit(self: *List) void {
    self.filter.deinit();
}

/// From the top, with nothing typed: a dialog that opens again.
pub fn reset(self: *List) void {
    self.scroll = .{};
    self.filter.clear();
}

/// Any of the chart's accounts: the one clicked on this frame.
// parameters: 6
pub fn list(ui: *Ui, theme: *const themes.Theme, key: uis.Key, context: *const Context, state: *List, chosen: ?Id) !?Id {
    const chart = context.chart();
    const all = try chart.ordered(context.scratch, try chart.rootIds(context.scratch));
    return pick(ui, theme, key, context, state, .{ .all = all, .chosen = chosen });
}

/// The field "filter" over the list `key`: the account clicked, or the first shown when Enter is pressed in the field.
// parameters: 6
pub fn pick(ui: *Ui, theme: *const themes.Theme, key: uis.Key, context: *const Context, state: *List, offer: Offer) !?Id {
    const fields = @import("infrastructure/ui/widgets.zig").field;

    const messages = @import("domain/shared.zig").messages;
    const typed = try fields.field(ui, theme, .{ .name = "filter" }, &state.filter, .{ .placeholder = messages.text("entry.ui.filter") });
    if (typed.changed) state.scroll = .{};
    const shown = try filtered(context, offer.all, state.filter.slice());

    const lists = @import("infrastructure/ui/widgets.zig").list;
    const rows: lists.Rows = .{ .count = shown.len, .height = ui.px(theme.row) };
    const range = try lists.begin(ui, theme, key, &state.scroll, rows, .{ .height = .{ .fixed = ui.px(offer.height) } });
    var clicked: ?Id = null;

    const tables = @import("infrastructure/ui/widgets.zig").table;

    const texts = @import("infrastructure/ui/widgets.zig").text;
    for (shown[range.first..range.end], range.first..) |id, index| {
        const same = if (offer.chosen) |found| ids.eql(found, id) else false;
        if ((try tables.row(ui, theme, index, same)).clicked) clicked = id;
        try texts.label(ui, theme, .{ .name = "name" }, try indented(context, id), .{ .width = .{ .grow = 1 } });
        try tables.endRow(ui);
    }
    if (shown.len == 0) try texts.label(ui, theme, .{ .name = "none" }, messages.text("entry.ui.filter.none"), .{ .kind = .muted });
    try lists.end(ui);
    const picked = if (typed.submitted and shown.len > 0) shown[0] else clicked;
    if (picked != null) ui.input.edited();
    return picked;
}

/// The accounts of `all` whose name has `text`, ignoring case and accents; all of them when it is empty.
pub fn filtered(context: *const Context, all: []const Id, text: []const u8) ![]const Id {
    const words = @import("commons/text.zig");
    const wanted = try words.normalize(context.scratch, text);
    if (wanted.len == 0) return all;
    var found: std.ArrayList(Id) = .empty;
    for (all) |id| {
        if (std.mem.indexOf(u8, try words.normalize(context.scratch, context.name(id)), wanted) != null) try found.append(context.scratch, id);
    }
    return found.items;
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
