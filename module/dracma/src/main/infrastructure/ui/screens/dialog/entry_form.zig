// imports: 20
//! The dialog that writes a new entry (Lançar); an entry is edited in its drawer (`statement_drawer.zig`). A saída
//! takes from the account and goes to the category; an entrada comes from the category into the account. More than one
//! installment makes a plan.
const std = @import("std");

const date = @import("domain/shared/date.zig");
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const messages = @import("domain/shared/messages.zig");
const lists = @import("infrastructure/ui/screens/account_list.zig");
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const waits = @import("infrastructure/ui/screens/wait.zig");
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const dates = @import("infrastructure/ui/widgets/date.zig");
const editors = @import("infrastructure/ui/widgets/editor.zig");
const fields = @import("infrastructure/ui/widgets/field.zig");
const pickers = @import("infrastructure/ui/widgets/picker.zig");
const texts = @import("infrastructure/ui/widgets/text.zig");

const kinds = [_][]const u8{ messages.text("entry.ui.kind.outgoing"), messages.text("entry.ui.kind.incoming") };

pub const Entry = struct {
    open: bool = false,
    /// Of the entry being written, made as the dialog opens: sent again after an answer that was lost, it is the same.
    id: Id = @splat(0),
    /// 0 a saída, 1 an entrada.
    kind: usize = 0,
    description: editors.Editor,
    note: editors.Editor,
    cents: i64 = 0,
    day: dates.Date = .{ .year = 1970, .month = 1, .day = 1 },
    picker: pickers.Picker = .{},
    installments: editors.Editor,
    realized: bool = true,
    account: ?Id = null,
    other: ?Id = null,
    lists: [2]lists.List,
    wait: waits.Wait = .{},
    said: contexts.Note = .{},

    pub fn init(gpa: std.mem.Allocator) Entry {
        return .{ .description = .init(gpa), .note = .init(gpa), .installments = .init(gpa), .lists = .{ .init(gpa), .init(gpa) } };
    }

    pub fn deinit(self: *Entry) void {
        self.description.deinit();
        self.note.deinit();
        self.installments.deinit();
        for (&self.lists) |*each| each.deinit();
    }

    /// Open, with the rest as new; the fields and the lists keep their memory.
    fn reopen(self: *Entry) void {
        self.* = .{ .description = self.description, .note = self.note, .installments = self.installments, .lists = self.lists, .open = true };
        for (&self.lists) |*each| each.reset();
    }

    /// A new entry on `account`, today.
    pub fn create(self: *Entry, context: *const Context, account: ?Id) !void {
        self.reopen();
        self.id = ids.random(context.book.io);
        self.account = account;
        self.day = shown(context.today);
        try self.description.set("");
        try self.note.set("");
        try self.installments.set("1");
    }

    /// The dialog and its calendar, over the screen; true when the book changed.
    pub fn build(self: *Entry, ui: *Ui, theme: *const themes.Theme, context: *Context) !bool {
        if (!self.open) return false;
        _ = pickers.dismiss(ui, &self.picker);

        const dialogs = @import("infrastructure/ui/widgets/dialog.zig");
        if (try dialogs.begin(ui, theme, .{ .name = "entry" }, messages.text("entry.ui.launch"), 760)) self.open = false;

        const tabs = @import("infrastructure/ui/widgets/tabs.zig");
        _ = try tabs.tabs(ui, theme, .{ .name = "kind" }, &kinds, &self.kind);
        try texts.label(ui, theme, .{ .name = "description_label" }, messages.text("entry.ui.description"), .{ .kind = .tag });
        const hint = messages.text("entry.ui.description.hint");
        const typed = try fields.field(ui, theme, .{ .name = "description" }, &self.description, .{ .placeholder = hint });
        try self.figures(ui, theme);
        try self.sides(ui, theme, context);
        try texts.label(ui, theme, .{ .name = "note_label" }, messages.text("entry.ui.note"), .{ .kind = .tag });
        _ = try fields.field(ui, theme, .{ .name = "note" }, &self.note, .{});

        const buttons = @import("infrastructure/ui/widgets/button.zig");
        _ = try buttons.checkbox(ui, theme, .{ .name = "realized" }, &self.realized, messages.text("entry.ui.realized"));
        try dialogs.foot(ui);
        try dialogs.said(ui, theme, self.said.text());
        try dialogs.actions(ui, theme);
        if (try buttons.button(ui, theme, .{ .name = "cancel" }, messages.text("ui.common.cancel"), .{})) self.open = false;
        const saved = try buttons.button(ui, theme, .{ .name = "save" }, messages.text("ui.common.save"), .{ .kind = .primary });
        try ui.close();
        try dialogs.end(ui);
        _ = try pickers.calendar(ui, theme, .{ .name = "calendar" }, &self.day, &self.picker);
        if (self.wait.take(context)) |answer| return self.written(context, if (answer.refusal) |found| try context.refusal(found) else null);
        if (!saved and !typed.submitted) return false;
        return self.save(context);
    }

    /// Valor, data and parcelas in a row.
    fn figures(self: *Entry, ui: *Ui, theme: *const themes.Theme) !void {
        _ = try ui.open(.{ .name = "figures" }, .{ .axis = .row, .width = .{ .grow = 1 }, .gap = ui.px(theme.space.large) });
        try column(ui, theme, "value", messages.text("entry.ui.value"));

        const moneys = @import("infrastructure/ui/widgets/money.zig");
        _ = try moneys.money(ui, theme, .{ .name = "value" }, &self.cents, .{ .width = .{ .fixed = ui.px(200) } });
        try ui.close();
        try column(ui, theme, "day", messages.text("entry.ui.date"));
        _ = try pickers.field(ui, theme, .{ .name = "day" }, self.day, &self.picker);
        try ui.close();
        try column(ui, theme, "plan", messages.text("entry.ui.installments"));
        _ = try fields.field(ui, theme, .{ .name = "installments" }, &self.installments, .{ .width = .{ .fixed = ui.px(80) } });
        try ui.close();
        try ui.close();
    }

    /// The account and the category, side by side.
    fn sides(self: *Entry, ui: *Ui, theme: *const themes.Theme, context: *const Context) !void {
        _ = try ui.open(.{ .name = "sides" }, .{ .axis = .row, .width = .{ .grow = 1 }, .gap = ui.px(theme.space.large) });
        const category = if (self.kind == 0) messages.text("entry.ui.category.to") else messages.text("entry.ui.category.from");
        const titles = [2][]const u8{ messages.text("entry.ui.account"), category };
        const chosen = [2]*?Id{ &self.account, &self.other };
        for (titles, chosen, 0..) |title, side, index| {
            _ = try ui.open(.{ .index = index }, .{ .width = .{ .grow = 1 }, .gap = ui.px(theme.space.small) });
            try texts.label(ui, theme, .{ .name = "label" }, title, .{ .kind = .tag });
            if (try lists.list(ui, theme, .{ .name = "list" }, context, &self.lists[index], side.*)) |clicked| side.* = clicked;
            try ui.close();
        }
        try ui.close();
    }

    fn save(self: *Entry, context: *Context) !bool {
        const missing = messages.text("entry.ui.sides.required");
        const account = self.account orelse return self.refuse(missing);
        const other = self.other orelse return self.refuse(missing);
        const total = self.count() orelse return self.refuse(messages.text("entry.ui.installments.invalid"));
        const refused = try self.write(context, if (self.kind == 0) .{ account, other } else .{ other, account }, total);
        return self.written(context, refused);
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

    fn count(self: *const Entry) ?u16 {
        const text = std.mem.trim(u8, self.installments.slice(), " ");
        const value = std.fmt.parseInt(u16, text, 10) catch return null;
        return if (value >= 1 and value <= 360) value else null;
    }

    /// Asks the ledger (the book's, or the facades') to move the value from `ends[0]` to `ends[1]`; the refusal in words,
    /// or null when written.
    fn write(self: *const Entry, context: *Context, ends: [2]Id, total: u16) !?[]const u8 {
        const io = context.book.io;

        const money = @import("domain/shared/money.zig");
        const amount: money.Money = .of(@intCast(@abs(self.cents)));

        const model = @import("domain/ledger/transaction.zig");
        const legs = [2]model.Leg{
            .{ .id = ids.random(io), .account = ends[0], .direction = .outgoing, .amount = amount },
            .{ .id = ids.random(io), .account = ends[1], .direction = .incoming, .amount = amount },
        };
        const description, const note = .{ trimmed(&self.description), trimmed(&self.note) };

        const writes = @import("infrastructure/ui/screens/entry_writes.zig");
        const refused = try writes.create(context, .{
            .id = self.id,
            .description = description,
            .note = note,
            .date = stored(self.day),
            .realized = self.realized,
            .plan = if (total > 1) .{ .total = total } else null,
            .legs = &legs,
            .source = .{ .random = io },
        });
        return if (refused) |found| try context.refusal(found) else null;
    }
};

fn trimmed(editor: *const editors.Editor) []const u8 {
    return std.mem.trim(u8, editor.slice(), " ");
}

/// A label over what follows, in a column the caller closes.
fn column(ui: *Ui, theme: *const themes.Theme, comptime name: []const u8, title: []const u8) !void {
    _ = try ui.open(.{ .name = name ++ "_column" }, .{ .gap = ui.px(theme.space.small) });
    try texts.label(ui, theme, .{ .name = "label" }, title, .{ .kind = .tag });
}

pub fn shown(day: date.Date) dates.Date {
    return .{ .year = day.year, .month = day.month, .day = day.day };
}

pub fn stored(day: dates.Date) date.Date {
    return .{ .year = @intCast(day.year), .month = day.month, .day = day.day };
}
