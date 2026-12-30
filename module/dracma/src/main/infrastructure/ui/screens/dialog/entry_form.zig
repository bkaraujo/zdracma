// imports: 13
//! The dialog that writes a new entry (Lançar), as the web does: the date, the value, the description and the two
//! accounts it moves between, always realized; and, only here, in how many installments. An entry is edited in its
//! drawer (`statement_drawer.zig`).
const std = @import("std");

const uses = @import("application/usecases/entries_use_case.zig");
const date = @import("domain/shared/date.zig");
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const messages = @import("domain/shared/messages.zig");
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const waits = @import("infrastructure/ui/screens/wait.zig");
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const dates = @import("infrastructure/ui/widgets/date.zig");
const dropdowns = @import("infrastructure/ui/widgets/dropdown.zig");
const editors = @import("infrastructure/ui/widgets/editor.zig");
const fields = @import("infrastructure/ui/widgets/field.zig");
const texts = @import("infrastructure/ui/widgets/text.zig");

/// The accounts that may be a side, in the order of the chart, and their names as options of the lists.
const Offered = struct { ids: []const Id, options: []const dropdowns.Option };

/// The dialog between frames, with the new entry as typed; `sides` are the lists of `from` and `to`.
pub const Entry = struct {
    open: bool = false,
    /// Of the entry being written, made as the dialog opens: sent again after an answer that was lost, it is the same.
    id: Id = @splat(0),
    /// The date as typed, `d/m/aaaa`.
    day: editors.Editor,
    description: editors.Editor,
    /// How many installments, as typed: 1 for none.
    installments: editors.Editor,
    cents: i64 = 0,
    /// Where the value leaves and where it goes.
    from: ?Id = null,
    to: ?Id = null,
    sides: [2]dropdowns.Dropdown,
    wait: waits.Wait = .{},
    said: contexts.Note = .{},

    pub fn init(gpa: std.mem.Allocator) Entry {
        return .{ .day = .init(gpa), .description = .init(gpa), .installments = .init(gpa), .sides = .{ .init(gpa), .init(gpa) } };
    }

    pub fn deinit(self: *Entry) void {
        self.day.deinit();
        self.description.deinit();
        self.installments.deinit();
        for (&self.sides) |*side| side.deinit();
    }

    /// A new entry, today, with nothing chosen.
    pub fn create(self: *Entry, context: *const Context) !void {
        self.* = .{ .day = self.day, .description = self.description, .installments = self.installments, .sides = self.sides, .open = true };
        for (&self.sides) |*side| side.reset();
        self.id = ids.random(context.book.io);
        var buffer: [10]u8 = undefined;
        const today: dates.Date = .{ .year = context.today.year, .month = context.today.month, .day = context.today.day };
        try self.day.set(today.format(&buffer));
        try self.description.set("");
        try self.installments.set("1");
    }

    /// The dialog and its lists, over the screen; true when the book changed.
    pub fn build(self: *Entry, ui: *Ui, theme: *const themes.Theme, context: *Context) !bool {
        if (!self.open) return false;
        for (&self.sides) |*side| _ = dropdowns.dismiss(ui, side);

        const dialogs = @import("infrastructure/ui/widgets/dialog.zig");
        if (try dialogs.begin(ui, theme, .{ .name = "entry" }, messages.text("entry.ui.new"), 560)) self.open = false;
        const typed = try self.figures(ui, theme);
        try texts.label(ui, theme, .{ .name = "description_label" }, messages.text("entry.ui.description"), .{ .kind = .tag });
        const written_description = try fields.field(ui, theme, .{ .name = "description" }, &self.description, .{});
        const offered = try offeredOf(context);
        try self.accounts(ui, theme, offered);
        try dialogs.foot(ui);
        try dialogs.said(ui, theme, self.said.shown(ui.input.edits));
        try dialogs.actions(ui, theme);

        const buttons = @import("infrastructure/ui/widgets/button.zig");
        if (try buttons.button(ui, theme, .{ .name = "cancel" }, messages.text("ui.common.cancel"), .{})) self.open = false;
        const saved = try buttons.button(ui, theme, .{ .name = "save" }, messages.text("ui.common.save"), .{ .kind = .primary });
        try ui.close();
        try dialogs.above(ui);
        try self.popups(ui, theme, offered);
        try dialogs.close(ui);
        if (self.wait.take(context)) |answer| return self.written(context, if (answer.refusal) |found| try context.refusal(found) else null);
        if (!saved and !typed and !written_description.submitted) return false;
        return self.save(context);
    }

    /// Data, valor and parcelas in a row; true when Enter was pressed in the first or the last.
    fn figures(self: *Entry, ui: *Ui, theme: *const themes.Theme) !bool {
        _ = try ui.open(.{ .name = "figures" }, .{ .axis = .row, .width = .{ .grow = 1 }, .gap = ui.px(theme.space.large) });
        try column(ui, theme, "day", messages.text("entry.ui.date"));
        const day = try fields.field(ui, theme, .{ .name = "day" }, &self.day, .{ .width = .{ .grow = 1 } });
        try ui.close();
        try column(ui, theme, "value", messages.text("entry.ui.value"));

        const moneys = @import("infrastructure/ui/widgets/money.zig");
        _ = try moneys.money(ui, theme, .{ .name = "value" }, &self.cents, .{ .width = .{ .grow = 1 } });
        try ui.close();
        try column(ui, theme, "plan", messages.text("entry.ui.installments"));
        const plan = try fields.field(ui, theme, .{ .name = "installments" }, &self.installments, .{ .width = .{ .grow = 1 } });
        try ui.close();
        try ui.close();
        return day.submitted or plan.submitted;
    }

    /// Sai de and Entra em, side by side.
    fn accounts(self: *Entry, ui: *Ui, theme: *const themes.Theme, offered: Offered) !void {
        _ = try ui.open(.{ .name = "sides" }, .{ .axis = .row, .width = .{ .grow = 1 }, .gap = ui.px(theme.space.large) });
        const titles = [2][]const u8{ messages.text("entry.ui.side.from"), messages.text("entry.ui.side.to") };
        for (titles, [2]?Id{ self.from, self.to }, 0..) |title, chosen, index| {
            _ = try ui.open(.{ .index = index }, .{ .width = .{ .grow = 1 }, .gap = ui.px(theme.space.small) });
            try texts.label(ui, theme, .{ .name = "label" }, title, .{ .kind = .tag });
            const closed: dropdowns.Shown = .{
                .chosen = if (chosen) |id| placeOf(offered.ids, id) else null,
                .options = offered.options,
                .placeholder = messages.text("entry.ui.choose"),
            };
            _ = try dropdowns.field(ui, theme, .{ .name = "side" }, &self.sides[index], closed);
            try ui.close();
        }
        try ui.close();
    }

    fn popups(self: *Entry, ui: *Ui, theme: *const themes.Theme, offered: Offered) !void {
        const offer: dropdowns.Offer = .{ .options = offered.options, .none = messages.text("entry.ui.combo.none"), .levels = true };
        if (try dropdowns.popup(ui, theme, .{ .name = "from" }, &self.sides[0], offer)) |picked| self.from = offered.ids[picked];
        if (try dropdowns.popup(ui, theme, .{ .name = "to" }, &self.sides[1], offer)) |picked| self.to = offered.ids[picked];
    }

    fn save(self: *Entry, context: *Context) !bool {
        const typed = dates.parse(self.day.slice()) orelse {
            const refusals = @import("domain/shared/refusal.zig");
            return self.refuse(try context.refusal(refusals.Refusal.validation("screen.day.invalid")));
        };
        const writes = @import("infrastructure/ui/screens/entry_writes.zig");
        const total = writes.installments(self.installments.slice()) orelse return self.refuse(try writes.badInstallments(context));
        const asked: uses.Launch = .{
            .id = self.id,
            .description = std.mem.trim(u8, self.description.slice(), " "),
            .cents = self.cents,
            .day = .{ .year = @intCast(typed.year), .month = typed.month, .day = typed.day },
            .installments = total,
            .account = self.from,
            .category = self.to,
        };

        const model = @import("domain/ledger/transaction.zig");
        var legs: [2]model.Leg = undefined;
        const spec = switch (uses.launched(asked, &legs, .{ .random = context.book.io })) {
            .done => |value| value,
            .refused => |refused| return self.refuse(try context.refusal(refused)),
        };
        const refused = try writes.create(context, spec);
        return self.written(context, if (refused) |found| try context.refusal(found) else null);
    }

    /// What the ledger answered: the dialog closes when the entry was kept, and stays while it is on its way.
    fn written(self: *Entry, context: *Context, refused: ?[]const u8) bool {
        if (refused) |text| return self.refuse(text);
        if (self.wait.hold(context, null)) return false;
        self.open = false;
        return true;
    }

    fn refuse(self: *Entry, text: []const u8) bool {
        self.said.set(text);
        return false;
    }
};

fn offeredOf(context: *const Context) !Offered {
    const entries: uses.EntriesUseCase = .{ .ledger = context.book.ledger() };
    const choices = try entries.choices(context.scratch);
    const found = try context.scratch.alloc(Id, choices.len);
    const options = try context.scratch.alloc(dropdowns.Option, choices.len);
    for (found, options, choices) |*id, *option, choice| {
        id.* = choice.id;
        option.* = .{ .text = choice.name, .depth = choice.depth, .pickable = choice.pickable };
    }
    return .{ .ids = found, .options = options };
}

fn placeOf(all: []const Id, wanted: Id) ?usize {
    for (all, 0..) |id, index| {
        if (ids.eql(id, wanted)) return index;
    }
    return null;
}

/// A label over what follows, in a column the caller closes.
fn column(ui: *Ui, theme: *const themes.Theme, comptime name: []const u8, title: []const u8) !void {
    _ = try ui.open(.{ .name = name ++ "_column" }, .{ .width = .{ .grow = 1 }, .gap = ui.px(theme.space.small) });
    try texts.label(ui, theme, .{ .name = "label" }, title, .{ .kind = .tag });
}
