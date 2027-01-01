//! The functions of `screens/dialog/budget_write`; the types name the ones that are their methods.
const messages = @import("domain/shared.zig").messages;
const Context = @import("infrastructure/ui/screens/context.zig").Context;
const types = @import("infrastructure/ui/screens/dialog/budget_write/types.zig");
const Kind = types.Kind;
const Write = types.Write;
const Theme = @import("infrastructure/ui/toolkit.zig").theme.Theme;
const Ui = @import("infrastructure/ui/toolkit.zig").ui.Ui;

fn lineOf(context: *const Context, kind: Kind, years: []const @import("commons/i18n.zig").Arg) ![]const u8 {
    if (kind == .copy) return messages.fill(context.scratch, "budget.ui.copy.line", years);
    return messages.fill(context.scratch, "budget.ui.clear.line", years);
}

/// After a write that was not refused at once: told now when it is kept already, else by `answered`.
pub fn sent(self: *Write, context: *Context, kind: Kind, year: u16) !void {
    self.asked = kind;
    self.year = year;
    if (!self.wait.hold(context, null)) try tell(self, context);
}

/// How the write on its way ended: told when kept, the reason in words when refused.
pub fn answered(self: *Write, context: *Context) !?[]const u8 {
    const answer = self.wait.take(context) orelse return null;
    if (answer.refusal) |refused| return try context.refusal(refused);
    try tell(self, context);
    return null;
}

fn tell(self: *const Write, context: *Context) !void {
    if (self.asked == .clear) return context.book.say(messages.text("budget.ui.cleared"));
    const years = [_]@import("commons/i18n.zig").Arg{
        .{ .name = "year", .value = .{ .plain = self.year } },
        .{ .name = "before", .value = .{ .plain = self.year - 1 } },
    };
    context.book.say(try messages.fill(context.scratch, "budget.ui.copied", &years));
}

/// The write, once confirmed.
pub fn build(self: *Write, ui: *Ui, theme: *const Theme, context: *const Context) !?Kind {
    const kind = self.confirming orelse return null;
    const i18n = @import("commons/i18n.zig");
    const years = [_]i18n.Arg{
        .{ .name = "year", .value = .{ .plain = context.period.year } },
        .{ .name = "before", .value = .{ .plain = context.period.year - 1 } },
    };

        const title = if (kind == .copy) messages.text("budget.ui.copy.title") else messages.text("budget.ui.clear.title");
    const line = try lineOf(context, kind, &years);

    const dialogs = @import("infrastructure/ui/widgets.zig").dialog;
    if (try dialogs.begin(ui, theme, .{ .name = "write" }, title, 480)) self.confirming = null;
    const texts = @import("infrastructure/ui/widgets.zig").text;
    try texts.label(ui, theme, .{ .name = "text" }, line, .{ .width = .{ .grow = 1 } });
    const replaced = messages.text("budget.ui.replaced");
    try texts.label(ui, theme, .{ .name = "replaced" }, replaced, .{ .kind = .muted, .width = .{ .grow = 1 } });
    try dialogs.foot(ui);
    try dialogs.actions(ui, theme);

    const buttons = @import("infrastructure/ui/widgets.zig").button;
    if (try buttons.button(ui, theme, .{ .name = "cancel" }, messages.text("ui.common.cancel"), .{})) self.confirming = null;
    const action = if (kind == .copy) messages.text("budget.ui.copy") else messages.text("budget.ui.clear");
    const pressed = try buttons.button(ui, theme, .{ .name = "save" }, action, .{ .kind = .primary });
    try ui.close();
    try dialogs.end(ui);
    if (!pressed) return null;
    self.confirming = null;
    return kind;
}
