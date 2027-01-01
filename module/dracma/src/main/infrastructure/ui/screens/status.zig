//! The state of an entry, the same wherever it shows: a badge with an icon, green with a check for Realizado and amber
//! with a clock for Planejado. Where it can change, both are side by side and the one it has stands out.
const messages = @import("domain/shared.zig").messages;
const themes = @import("infrastructure/ui/toolkit.zig").theme;
const uis = @import("infrastructure/ui/toolkit.zig").ui;
const Ui = uis.Ui;
const badges = @import("infrastructure/ui/widgets.zig").badge;

/// How the two states show, Realizado first: `indexOf` gives the place of each.
const marks = [_]badges.Mark{
    .{ .icon = .@"circle-check", .text = messages.text("entry.ui.realized"), .tone = .positive },
    .{ .icon = .clock, .text = messages.text("statement.ui.show.planned"), .tone = .warning },
};

pub fn badge(ui: *Ui, theme: *const themes.Theme, key: uis.Key, realized: bool) !void {
    try badges.marked(ui, theme, key, marks[indexOf(realized)]);
}

/// The state in a line as high as a field, so that it changes nothing around it to edit it: the badge, or, with
/// `editing`, the choice.
pub fn field(ui: *Ui, theme: *const themes.Theme, key: uis.Key, realized: *bool, editing: bool) !void {
    const height: uis.Size = .{ .fixed = ui.px(theme.row) };
    _ = try ui.open(key, .{ .axis = .row, .width = .{ .grow = 1 }, .height = height, .cross = .center });
    if (editing) {
        var chosen = indexOf(realized.*);
        if (try badges.choice(ui, theme, .{ .name = "choice" }, &marks, &chosen)) realized.* = chosen == 0;
    } else try badge(ui, theme, .{ .name = "badge" }, realized.*);
    try ui.close();
}

fn indexOf(realized: bool) usize {
    return if (realized) 0 else 1;
}
