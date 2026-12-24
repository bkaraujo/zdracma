//! The dialog over Componentes, to try the dialog widget: it asks to save the entry of the example.
const Theme = @import("infrastructure/ui/toolkit/theme.zig").Theme;
const Ui = @import("infrastructure/ui/toolkit/ui.zig").Ui;

pub const Confirm = struct {
    open: bool = false,

    /// True when Salvar was pressed.
    pub fn build(self: *Confirm, ui: *Ui, theme: *const Theme) !bool {
        if (!self.open) return false;

        const dialogs = @import("infrastructure/ui/widgets/dialog.zig");
        if (try dialogs.begin(ui, theme, .{ .name = "dialog" }, "Confirmar", 360)) self.open = false;

        const texts = @import("infrastructure/ui/widgets/text.zig");
        try texts.label(ui, theme, .{ .name = "text" }, "Salvar o lançamento?", .{});
        try dialogs.foot(ui);
        try dialogs.actions(ui, theme);

        const buttons = @import("infrastructure/ui/widgets/button.zig");
        if (try buttons.button(ui, theme, .{ .name = "cancel" }, "Cancelar", .{})) self.open = false;
        const saved = try buttons.button(ui, theme, .{ .name = "ok" }, "Salvar", .{ .kind = .primary });
        if (saved) self.open = false;
        try ui.close();
        try dialogs.end(ui);
        return saved;
    }
};
