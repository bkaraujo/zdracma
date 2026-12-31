//! Sobre, a tab of Configuração: the version of the format on disk, where the book lives and the font's license.
const messages = @import("domain/shared.zig").messages;
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;

/// The label and the text of each line, in the order shown.
const lines = [_][2][]const u8{
    .{ messages.text("about.program"), messages.text("about.program.text") },
    .{ messages.text("about.data"), messages.text("about.data.desktop") },
    .{ messages.text("about.font"), messages.text("about.font.text") },
    .{ messages.text("about.icons"), messages.text("about.icons.text") },
    .{ messages.text("about.values"), messages.text("about.values.desktop") },
};

pub fn build(ui: *Ui, theme: *const themes.Theme) !void {
    const cards = @import("infrastructure/ui/widgets/card.zig");
    try cards.begin(ui, theme, .{ .name = "about" }, .{});

    const texts = @import("infrastructure/ui/widgets/text.zig");
    for (lines, 0..) |line, index| {
        _ = try ui.open(.{ .index = index }, .{ .width = .{ .grow = 1 }, .gap = ui.px(theme.space.small) });
        try texts.label(ui, theme, .{ .name = "label" }, line[0], .{ .kind = .tag });
        try texts.label(ui, theme, .{ .name = "text" }, line[1], .{ .width = .{ .grow = 1 } });
        try ui.close();
    }
    try cards.end(ui);
}
