//! The dialog of Administração: Confirme sua senha. The password typed again enters the administrator mode; Cancelar,
//! Escape or a click outside goes back to where the screen was.
const std = @import("std");

const Here = @import("infrastructure/ui/screens/access/gate.zig").Here;
const Administration = @import("infrastructure/ui/screens/admin/admin.zig").Administration;

pub fn build(self: *Administration, here: Here, login: []const u8) !void {
    const ui = here.ui;
    const theme = here.theme;

    const buttons = @import("infrastructure/ui/widgets/button.zig");
    const dialogs = @import("infrastructure/ui/widgets/dialog.zig");
    const texts = @import("infrastructure/ui/widgets/text.zig");
    const entry = @import("infrastructure/ui/screens/access/entry.zig");
    const closing = try dialogs.begin(ui, theme, .{ .name = "sudo" }, "Confirme sua senha", 440);
    const first = try std.fmt.allocPrint(here.scratch, "A Administração mostra a saúde de todo o {s}.", .{self.target});
    try texts.label(ui, theme, .{ .name = "first" }, first, .{ .kind = .muted, .width = .{ .grow = 1 } });
    const minutes_text = try std.fmt.allocPrint(here.scratch, "O modo administrador vale {d} minutos e não renova com o uso.", .{
        self.lasts_ms / std.time.ms_per_min,
    });
    try texts.label(ui, theme, .{ .name = "second" }, minutes_text, .{ .kind = .muted, .width = .{ .grow = 1 } });
    const caption = try std.fmt.allocPrint(here.scratch, "Senha de {s}", .{login});
    const typed = try entry.labeled(here, &self.password, .{ .name = "password", .caption = caption, .secret = true });
    try dialogs.foot(ui);
    try dialogs.said(ui, theme, self.said.text());
    try dialogs.actions(ui, theme);
    const cancel = try buttons.button(ui, theme, .{ .name = "cancel" }, "Cancelar", .{});
    const confirm = try buttons.button(ui, theme, .{ .name = "confirm" }, "Confirmar", .{ .kind = .primary });
    try ui.close();
    try dialogs.end(ui);
    if (typed.changed) self.said = .{};
    if (closing or cancel) {
        self.phase = self.back;
        self.password.clear();
        self.said = .{};
        return;
    }
    if (!(confirm or typed.submitted)) return;
    const outcome = self.facade.enter(here.scratch, self.password.slice());
    self.password.clear();
    switch (outcome) {
        .refused => |why| if (!self.ended(why)) self.said.set(try here.said(why)),
        .done => |sudo| {
            self.said = .{};
            self.phase = .locked;
            self.kept(sudo, here.now);
            if (self.phase == .on) here.tell("Modo administrador ativo até {s}", .{self.until.text()});
        },
    }
}
