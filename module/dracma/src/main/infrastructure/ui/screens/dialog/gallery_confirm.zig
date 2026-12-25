//! The dialog over Componentes, to try the dialog widget: it asks to save the entry of the example.
const Theme = @import("infrastructure/ui/toolkit/theme.zig").Theme;
const Ui = @import("infrastructure/ui/toolkit/ui.zig").Ui;

pub const Confirm = struct {
    open: bool = false,

    /// True when Salvar was pressed.
    pub fn build(self: *Confirm, ui: *Ui, theme: *const Theme) !bool {
        if (!self.open) return false;

        const dialogs = @import("infrastructure/ui/widgets/dialog.zig");

        const messages = @import("domain/shared/messages.zig");
        if (try dialogs.begin(ui, theme, .{ .name = "dialog" }, messages.text("ui.common.confirm"), 360)) self.open = false;

        const texts = @import("infrastructure/ui/widgets/text.zig");
        try texts.label(ui, theme, .{ .name = "text" }, messages.text("gallery.confirm.text"), .{});
        try dialogs.foot(ui);
        try dialogs.actions(ui, theme);

        const buttons = @import("infrastructure/ui/widgets/button.zig");
        if (try buttons.button(ui, theme, .{ .name = "cancel" }, messages.text("ui.common.cancel"), .{})) self.open = false;
        const saved = try buttons.button(ui, theme, .{ .name = "ok" }, messages.text("ui.common.save"), .{ .kind = .primary });
        if (saved) self.open = false;
        try ui.close();
        try dialogs.end(ui);
        return saved;
    }
};
