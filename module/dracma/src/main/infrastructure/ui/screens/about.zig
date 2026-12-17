//! Sobre: the version of the format on disk, where the book lives and the font's license.
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;

const lines = [_][2][]const u8{
    .{ "Programa", "dracma: finanças pessoais, sem nuvem obrigatória." },
    .{ "Dados", "O livro fica neste computador, em $XDG_DATA_HOME/dracma (ou ~/.local/share/dracma)." },
    .{ "Fonte", "Liberation Sans, licença SIL Open Font License 1.1." },
    .{ "Ícones", "Font Awesome Free 7.3.1 by Fonticons, Inc. (fontawesome.com), licença CC BY 4.0." },
    .{ "Valores", "Todo valor tem duas casas decimais; datas pelo calendário do computador (UTC)." },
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
