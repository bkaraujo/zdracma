//! A dropdown: a closed field that shows the option chosen (or a placeholder, muted) and opens its list on a click,
//! Enter, Space or the down arrow. The list floats over the screen at the field, a field over it filtering the options
//! as it is typed (only those whose text has it stay, ignoring case and accents). The arrows move among them, Enter or a click
//! picks, Escape, Tab or a click outside closes it. In a dialog, call `dismiss` before the dialog takes Escape, and
//! describe the list with `popup` once the dialog's card is closed, so it is drawn over the card. More options than fit
//! show a scroll bar. A list of `levels` is a tree: what is typed keeps the groups over what it finds, and an option
//! that is not `pickable` only shows where the others are.
const std = @import("std");

const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const buttons = @import("infrastructure/ui/widgets/button.zig");
const editors = @import("infrastructure/ui/widgets/editor.zig");
const lists = @import("infrastructure/ui/widgets/list.zig");
const texts = @import("infrastructure/ui/widgets/text.zig");

/// An option: its text and how deep it sits under groups (indented; the ones at the top in bold). One that is not
/// `pickable` is only shown, muted.
pub const Option = struct { text: []const u8, depth: usize = 0, pickable: bool = true };

/// How many options show before the list scrolls.
const rows_seen = 7;
/// The least width of a list of `levels`, logical pixels: the field may be narrower than the names under their groups.
const levels_width = 340;

/// The state of a dropdown, which the app keeps between frames; the option chosen is not here, but in `Shown`.
pub const Dropdown = struct {
    open: bool = false,
    /// The list opened on this frame: its filter takes the keyboard.
    fresh: bool = false,
    filter: editors.Editor,
    scroll: lists.Scroll = .{},
    /// The option the keyboard is on, among those shown.
    cursor: usize = 0,
    /// The cursor last brought into sight: the list only moves by itself when the cursor does, so the wheel and the
    /// scroll bar are free to leave it.
    revealed: ?usize = null,
    /// The closed field, which takes the keyboard back when an option is picked or Escape closes the list.
    anchor: uis.Id = uis.nobody,

    pub fn init(gpa: std.mem.Allocator) Dropdown {
        return .{ .filter = .init(gpa) };
    }

    pub fn deinit(self: *Dropdown) void {
        self.filter.deinit();
    }

    /// Closed, with nothing typed: a dialog that opens again.
    pub fn reset(self: *Dropdown) void {
        self.* = .{ .filter = self.filter, .anchor = self.anchor };
        self.filter.clear();
    }

    /// From the first option: the filter changed.
    fn restart(self: *Dropdown) void {
        self.cursor = 0;
        self.scroll = .{};
        self.revealed = null;
    }

    /// Closed, the keyboard back on the closed field.
    fn close(self: *Dropdown, ui: *Ui) void {
        self.open = false;
        ui.focus = self.anchor;
    }
};

/// What the closed field shows: the option chosen (its index in the options), or the placeholder.
pub const Shown = struct { chosen: ?usize, options: []const Option, placeholder: []const u8 };

/// The closed field; true when it opened the list.
pub fn field(ui: *Ui, theme: *const themes.Theme, key: uis.Key, state: *Dropdown, shown: Shown) !bool {
    const height: uis.Size = .{ .fixed = ui.px(theme.row) };
    const padding: uis.Insets = .symmetric(ui.px(theme.space.medium), 0);
    const gap = ui.px(theme.space.small);
    state.anchor = try ui.open(key, .{ .axis = .row, .width = .{ .grow = 1 }, .height = height, .padding = padding, .cross = .center, .gap = gap });
    const interaction = try ui.interact(.{ .focusable = true });
    try ui.paint(.{ .fill = .{ .color = buttons.shade(theme, interaction, theme.palette.surface), .radius = theme.radius } });
    try buttons.outline(ui, theme, interaction.focused or state.open, theme.radius);
    const chosen: ?Option = if (shown.chosen) |index| shown.options[index] else null;
    const text = if (chosen) |option| option.text else shown.placeholder;
    try texts.label(ui, theme, .{ .name = "text" }, text, .{ .kind = if (chosen == null) .muted else .body, .width = .{ .grow = 1 } });
    try chevron(ui, theme);
    try ui.close();
    const asked = buttons.activated(ui, interaction) or (interaction.focused and ui.input.take(.down, .{}));
    if (!asked) return false;
    state.reset();
    state.open = true;
    state.fresh = true;
    state.cursor = shown.chosen orelse 0;
    return true;
}

/// A small arrow down at the field's end.
fn chevron(ui: *Ui, theme: *const themes.Theme) !void {
    const side: uis.Size = .{ .fixed = ui.px(10) };
    _ = try ui.leaf(.{ .name = "chevron" }, .{ .width = side, .height = side });
    const width = buttons.ring(ui, 2);
    const color = theme.palette.muted;
    try ui.paint(.{ .segment = .{ .from = .{ 0.1, 0.3 }, .to = .{ 0.5, 0.7 }, .width = width, .color = color } });
    try ui.paint(.{ .segment = .{ .from = .{ 0.5, 0.7 }, .to = .{ 0.9, 0.3 }, .width = width, .color = color } });
}

/// Escape closes the list, when open, before anything else takes it (the dialog). True when it did.
pub fn dismiss(ui: *Ui, state: *Dropdown) bool {
    if (!state.open or !ui.input.take(.escape, .{})) return false;
    state.close(ui);
    return true;
}

/// What the list offers, what it says when the filter leaves nothing, and whether the options are a tree in its order.
pub const Offer = struct { options: []const Option, none: []const u8, levels: bool = false };

/// The list, while open, over the screen at the closed field: the index in `options` of the option picked.
pub fn popup(ui: *Ui, theme: *const themes.Theme, key: uis.Key, state: *Dropdown, offer: Offer) !?usize {
    if (!state.open) return null;
    ui.holding.now = true;
    const at = place(ui, theme, state, offer.levels);
    _ = try ui.open(key, .{ .layer = true, .padding = at.padding });
    const outside = try ui.interact(.{});
    const box = try ui.open(.{ .name = "box" }, .{ .width = .{ .fixed = at.width }, .gap = ui.px(theme.space.small) });
    _ = try ui.interact(.{});
    // A press on the scroll bar, or on an option that can't be picked, drops the focus: the filter takes it back.
    if (state.fresh or ui.focus == uis.nobody) ui.focus = box.child("filter");
    state.fresh = false;

    const fields = @import("infrastructure/ui/widgets/field.zig");
    const messages = @import("domain/shared/messages.zig");
    const typed = try fields.field(ui, theme, .{ .name = "filter" }, &state.filter, .{ .placeholder = messages.text("widgets.dropdown.filter") });
    if (typed.changed) state.restart();
    const find = if (offer.levels) &leveled else &filtered;
    const shown = try find(ui.scratch, offer.options, state.filter.slice());
    const rows: lists.Rows = .{ .count = shown.len, .height = ui.px(theme.row) };
    const placed = ui.rectOf(box.child("options")) != null;
    if (typed.focused) steer(ui, state, rows, .{ .options = offer.options, .indexes = shown, .placed = placed });
    const clicked = try list(ui, theme, state, offer, shown);
    try ui.close();
    try ui.close();
    const entered: ?usize = if (typed.submitted) pickedAt(offer.options, shown, state.cursor) else null;
    return settle(ui, state, entered orelse clicked, outside.clicked or (ui.focus != uis.nobody and !typed.focused));
}

/// The option of the row `at`, when there is one and it may be picked.
fn pickedAt(options: []const Option, shown: []const usize, at: usize) ?usize {
    if (at >= shown.len or !options[shown[at]].pickable) return null;
    return shown[at];
}

/// An option picked closes the list and gives the keyboard back to the field; a click outside, or the keyboard gone
/// elsewhere (Tab), only closes it.
fn settle(ui: *Ui, state: *Dropdown, picked: ?usize, left: bool) ?usize {
    if (picked) |index| {
        ui.input.edited();
        state.close(ui);
        return index;
    }
    if (left) state.open = false;
    return null;
}

/// Where the list goes, in physical pixels: the padding that puts it there in a layer over the screen, and its width.
const Place = struct { padding: uis.Insets, width: i32 };

/// Over the closed field, as wide as it (or wider, for `levels`), where it was in the frame before; up and left enough
/// for the list to fit the screen.
fn place(ui: *const Ui, theme: *const themes.Theme, state: *const Dropdown, levels: bool) Place {
    const screen = ui.bounds();
    const anchor = ui.rectOf(state.anchor) orelse screen;
    const height = ui.px(theme.row) * (rows_seen + 1) + ui.px(theme.space.small);
    const top = std.math.clamp(anchor.y - screen.y, 0, @max(screen.h - height, 0));
    if (!levels) return .{ .padding = .{ .left = anchor.x - screen.x, .top = top }, .width = anchor.w };
    const width = @min(@max(anchor.w, ui.px(levels_width)), screen.w);
    const left = std.math.clamp(anchor.x - screen.x, 0, screen.w - width);
    return .{ .padding = .{ .left = left, .top = top }, .width = width };
}

/// The options in sight, by their indexes.
const Listed = struct {
    options: []const Option,
    indexes: []const usize,
    /// The list was there in the frame before: until then its height is not known, and it does not scroll.
    placed: bool,

    /// The first row that may be picked from `from` on, or before it when `back`.
    fn next(self: Listed, from: usize, back: bool) ?usize {
        var at = from;
        while (at < self.indexes.len) : (at = if (back) at -% 1 else at + 1) {
            if (self.options[self.indexes[at]].pickable) return at;
        }
        return null;
    }
};

/// The up and down arrows move the option the keyboard is on, over those that may be picked, and the list brings it
/// into sight when it moves.
fn steer(ui: *Ui, state: *Dropdown, rows: lists.Rows, shown: Listed) void {
    if (rows.count == 0) return;
    if (ui.input.take(.up, .{})) state.cursor = shown.next(state.cursor -% 1, true) orelse state.cursor;
    if (ui.input.take(.down, .{})) state.cursor = shown.next(state.cursor + 1, false) orelse state.cursor;
    const at = @min(state.cursor, rows.count - 1);
    state.cursor = shown.next(at, false) orelse shown.next(at, true) orelse at;
    if (state.revealed == state.cursor) return;
    if (shown.placed) state.revealed = state.cursor;
    lists.reveal(&state.scroll, state.cursor, rows, rows.height * rows_seen);
}

/// The indexes of `options` whose text has `text`, ignoring case and accents; all when it is empty.
pub fn filtered(scratch: std.mem.Allocator, options: []const Option, text: []const u8) ![]const usize {
    const words = @import("commons/text.zig");
    const wanted = try words.normalize(scratch, text);
    var found: std.ArrayList(usize) = .empty;
    for (options, 0..) |option, index| {
        if (wanted.len == 0 or std.mem.indexOf(u8, try words.normalize(scratch, option.text), wanted) != null) try found.append(scratch, index);
    }
    return found.items;
}

/// The indexes of `options`, a tree in its order, that have `text` or are under one that has it, and the groups over
/// them, for where each one is to be seen; all when it is empty.
pub fn leveled(scratch: std.mem.Allocator, options: []const Option, text: []const u8) ![]const usize {
    const matched = try scratch.alloc(bool, options.len);
    @memset(matched, false);
    for (try filtered(scratch, options, text)) |index| matched[index] = true;
    const kept = try scratch.alloc(bool, options.len);
    @memset(kept, false);
    var over: std.ArrayList(usize) = .empty;
    for (options, 0..) |option, index| {
        while (over.items.len > 0 and options[over.items[over.items.len - 1]].depth >= option.depth) _ = over.pop();
        if (over.items.len > 0 and matched[over.items[over.items.len - 1]]) matched[index] = true;
        try over.append(scratch, index);
        if (!matched[index]) continue;
        for (over.items) |each| kept[each] = true;
    }
    var found: std.ArrayList(usize) = .empty;
    for (kept, 0..) |keeps, index| {
        if (keeps) try found.append(scratch, index);
    }
    return found.items;
}

/// The options shown, or a line that none is: the one clicked.
fn list(ui: *Ui, theme: *const themes.Theme, state: *Dropdown, offer: Offer, shown: []const usize) !?usize {
    const height = ui.px(theme.row);
    const rows: lists.Rows = .{ .count = shown.len, .height = height };
    const seen: uis.Size = .{ .fixed = height * @as(i32, @intCast(@max(@min(shown.len, rows_seen), 1))) };
    const bar = shown.len > rows_seen;
    const range = try lists.begin(ui, theme, .{ .name = "options" }, &state.scroll, rows, .{ .height = seen, .bar = bar, .border = true });
    var clicked: ?usize = null;
    for (shown[range.first..range.end], range.first..) |index, at| {
        if (try row(ui, theme, offer.options[index], at, at == state.cursor)) clicked = index;
    }
    if (shown.len == 0) try texts.label(ui, theme, .{ .name = "none" }, offer.none, .{ .kind = .muted });
    if (bar) try lists.endBar(ui) else try lists.end(ui);
    return clicked;
}

/// An option, indented by its depth; true when clicked. One that can't be picked is muted and does not answer.
fn row(ui: *Ui, theme: *const themes.Theme, option: Option, at: usize, current: bool) !bool {
    const indent = ui.px(theme.space.medium) + ui.px(16) * @as(i32, @intCast(option.depth));
    const padding: uis.Insets = .{ .left = indent, .right = ui.px(theme.space.medium) };
    const height: uis.Size = .{ .fixed = ui.px(theme.row) };
    _ = try ui.open(.{ .index = at }, .{ .axis = .row, .width = .{ .grow = 1 }, .height = height, .padding = padding, .cross = .center });
    const interaction = try ui.interact(.{});
    const lit = option.pickable;
    const fill = if (current and lit) theme.palette.selection else if (interaction.hovered and lit) theme.palette.hover else theme.palette.surface;
    try ui.paint(.{ .fill = .{ .color = fill } });
    const color = if (lit) null else theme.palette.muted;
    const kind: texts.Kind = if (option.depth == 0) .strong else .body;
    try texts.label(ui, theme, .{ .name = "text" }, option.text, .{ .kind = kind, .color = color, .width = .{ .grow = 1 } });
    try ui.close();
    return interaction.clicked and lit;
}
