//! Excluir lançamento: what goes, of which day and value, asked before it goes with all its lines. Cancelar, Escape or
//! a click outside keep it.
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const waits = @import("infrastructure/ui/screens/wait.zig");
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;

/// The dialog between frames, with the removal it sent while it is on its way.
pub const Removal = struct {
    /// The entry asked to go; null when closed.
    target: ?Id = null,
    wait: waits.Wait = .{},
    said: contexts.Note = .{},

    pub fn ask(self: *Removal, id: Id) void {
        self.* = .{ .target = id };
    }

    pub fn open(self: *const Removal) bool {
        return self.target != null;
    }

    /// The dialog, over everything; true when the entry went.
    pub fn build(self: *Removal, ui: *Ui, theme: *const themes.Theme, context: *Context) !bool {
        const id = self.target orelse return false;
        const found = context.ledger().transactions.find(id) orelse {
            self.target = null;
            return false;
        };
        const dialogs = @import("infrastructure/ui/widgets/dialog.zig");

        const messages = @import("domain/shared/messages.zig");
        if (try dialogs.begin(ui, theme, .{ .name = "removal" }, messages.text("entry.ui.removal.title"), 460)) self.target = null;
        const first = try messages.fill(context.scratch, "entry.ui.removal.what", &.{.{ .name = "name", .value = .{ .text = found.shown() } }});

        const texts = @import("infrastructure/ui/widgets/text.zig");
        try texts.label(ui, theme, .{ .name = "what" }, first, .{ .width = .{ .grow = 1 } });
        const day = try contexts.day(context.scratch, found.date);
        const amount = try context.amount(found.amount());
        const second = try messages.fill(context.scratch, "entry.ui.removal.when", &.{
            .{ .name = "day", .value = .{ .text = day } },
            .{ .name = "amount", .value = .{ .text = amount } },
        });
        try texts.label(ui, theme, .{ .name = "when" }, second, .{ .width = .{ .grow = 1 } });
        try texts.label(ui, theme, .{ .name = "then" }, messages.text("entry.ui.removal.then"), .{ .width = .{ .grow = 1 } });
        try dialogs.foot(ui);
        try dialogs.said(ui, theme, self.said.shown(ui.input.edits));
        try dialogs.actions(ui, theme);

        const buttons = @import("infrastructure/ui/widgets/button.zig");
        if (try buttons.button(ui, theme, .{ .name = "cancel" }, messages.text("ui.common.cancel"), .{ .kind = .quiet })) self.target = null;
        const confirmed = try buttons.button(ui, theme, .{ .name = "delete" }, messages.text("ui.common.delete"), .{ .kind = .danger });
        try ui.close();
        try dialogs.end(ui);
        if (self.wait.take(context)) |answer| return self.answered(context, answer.refusal);
        if (!confirmed) return false;

        const writes = @import("infrastructure/ui/screens/entry_writes.zig");
        const refused = try writes.remove(context, id);
        if (self.wait.hold(context, refused)) return false;
        return self.answered(context, refused);
    }

    fn answered(self: *Removal, context: *Context, answer: anytype) !bool {
        if (answer) |refused| {
            self.said.set(try context.refusal(refused));
            return false;
        }
        self.target = null;
        return true;
    }
};
