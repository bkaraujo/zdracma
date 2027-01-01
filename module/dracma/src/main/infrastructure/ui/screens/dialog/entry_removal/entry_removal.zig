//! The functions of `screens/dialog/entry_removal`; the types name the ones that are their methods.
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const types = @import("infrastructure/ui/screens/dialog/entry_removal/types.zig");
const Removal = types.Removal;
const themes = @import("infrastructure/ui/toolkit.zig").theme;
const uis = @import("infrastructure/ui/toolkit.zig").ui;
const Ui = uis.Ui;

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
    const dialogs = @import("infrastructure/ui/widgets.zig").dialog;

    const messages = @import("domain/shared.zig").messages;
    if (try dialogs.begin(ui, theme, .{ .name = "removal" }, messages.text("entry.ui.removal.title"), 460)) self.target = null;
    const first = try messages.fill(context.scratch, "entry.ui.removal.what", &.{.{ .name = "name", .value = .{ .text = found.shown() } }});

    const texts = @import("infrastructure/ui/widgets.zig").text;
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

    const buttons = @import("infrastructure/ui/widgets.zig").button;
    if (try buttons.button(ui, theme, .{ .name = "cancel" }, messages.text("ui.common.cancel"), .{ .kind = .quiet })) self.target = null;
    const confirmed = try buttons.button(ui, theme, .{ .name = "delete" }, messages.text("ui.common.delete"), .{ .kind = .danger });
    try ui.close();
    try dialogs.end(ui);
    if (self.wait.take(context)) |answer| return answered(self, context, answer.refusal);
    if (!confirmed) return false;

    const writes = @import("infrastructure/ui/screens/entry_writes.zig");
    const refused = try writes.remove(context, id);
    if (self.wait.hold(context, refused)) return false;
    return answered(self, context, refused);
}

fn answered(self: *Removal, context: *Context, answer: anytype) !bool {
    if (answer) |refused| {
        self.said.set(try context.refusal(refused));
        return false;
    }
    self.target = null;
    return true;
}
