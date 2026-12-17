//! The dialog over Componentes, to try the dialog widget: it asks to save the entry of the example.
const Theme = @import("infrastructure/ui/toolkit/theme.zig").Theme;
const Ui = @import("infrastructure/ui/toolkit/ui.zig").Ui;
const buttons = @import("infrastructure/ui/widgets/button.zig");
const dialogs = @import("infrastructure/ui/widgets/dialog.zig");
const texts = @import("infrastructure/ui/widgets/text.zig");

pub const Confirm = struct {
    open: bool = false,

    /// True when Salvar was pressed.
    pub fn build(self: *Confirm, ui: *Ui, theme: *const Theme) !bool {
        if (!self.open) return false;
        if (try dialogs.begin(ui, theme, .{ .name = "dialog" }, "Confirmar", 360)) self.open = false;
        try texts.label(ui, theme, .{ .name = "text" }, "Salvar o lançamento?", .{});
        try dialogs.actions(ui, theme);
        if (try buttons.button(ui, theme, .{ .name = "cancel" }, "Cancelar", .{})) self.open = false;
        const saved = try buttons.button(ui, theme, .{ .name = "ok" }, "Salvar", .{ .kind = .primary });
        if (saved) self.open = false;
        try ui.close();
        try dialogs.end(ui);
        return saved;
    }
};
