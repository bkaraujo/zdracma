//! What a screen over the facades shows when they could not list: why, and the button that lists again.
const mirrors = @import("infrastructure/ui/screens/facade/mirror.zig");
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const Ui = @import("infrastructure/ui/toolkit/ui.zig").Ui;

/// Why the last listing failed, with "Tentar de novo"; nothing when it did not.
pub fn failure(ui: *Ui, theme: *const themes.Theme, source: *mirrors.Mirror) !void {
    const why = source.failure orelse return;

    const texts = @import("infrastructure/ui/widgets/text.zig");
    try texts.label(ui, theme, .{ .name = "failure" }, @errorName(why), .{ .color = theme.palette.negative });

    const buttons = @import("infrastructure/ui/widgets/button.zig");
    if (try buttons.button(ui, theme, .{ .name = "reload" }, "Tentar de novo", .{})) source.reload();
}

/// The whole screen when there is no copy yet: only the failure.
pub fn screen(ui: *Ui, theme: *const themes.Theme, source: *mirrors.Mirror) !void {
    _ = try ui.open(.{ .name = "screen" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = ui.px(theme.space.medium) });
    try failure(ui, theme, source);
    try ui.close();
}
