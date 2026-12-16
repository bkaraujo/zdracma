//! Sobre: the version of the format on disk, where the book lives and the font's license.
const uis = @import("ui/ui.zig");
const themes = @import("ui/theme.zig");
const texts = @import("ui/widgets/text.zig");
const cards = @import("ui/widgets/card.zig");
const Ui = uis.Ui;

const lines = [_][2][]const u8{
    .{ "Programa", "dracma: finanças pessoais, sem nuvem obrigatória." },
    .{ "Dados", "O livro fica neste computador, em $XDG_DATA_HOME/dracma (ou ~/.local/share/dracma)." },
    .{ "Fonte", "Liberation Sans, licença SIL Open Font License 1.1." },
    .{ "Ícones", "Font Awesome Free 7.3.1 (sol, lua e computador), licença CC BY 4.0, fontawesome.com." },
    .{ "Valores", "Todo valor tem duas casas decimais; datas pelo calendário do computador (UTC)." },
};

pub fn build(ui: *Ui, theme: *const themes.Theme) !void {
    try cards.begin(ui, theme, .{ .name = "about" }, .{});
    for (lines, 0..) |line, index| {
        _ = try ui.open(.{ .index = index }, .{ .width = .{ .grow = 1 }, .gap = ui.px(theme.space.small) });
        try texts.label(ui, theme, .{ .name = "label" }, line[0], .{ .kind = .tag });
        try texts.label(ui, theme, .{ .name = "text" }, line[1], .{ .width = .{ .grow = 1 } });
        try ui.close();
    }
    try cards.end(ui);
}
