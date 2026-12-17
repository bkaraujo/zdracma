// imports: 19
//! The dialog that writes an entry: Lançar a new one or Editar one of two legs. A saída takes from the account and
//! goes to the category; an entrada comes from the category into the account. More than one installment makes a plan.
const std = @import("std");

const actions = @import("infrastructure/ui/shell/actions.zig");
const lists = @import("infrastructure/ui/screens/account_list.zig");
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const model = @import("domain/ledger/transaction.zig");
const date = @import("domain/shared/date.zig");
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const money = @import("domain/shared/money.zig");
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const dates = @import("infrastructure/ui/widgets/date.zig");
const editors = @import("infrastructure/ui/widgets/editor.zig");
const fields = @import("infrastructure/ui/widgets/field.zig");
const pickers = @import("infrastructure/ui/widgets/picker.zig");
const texts = @import("infrastructure/ui/widgets/text.zig");

const kinds = [_][]const u8{ "Saída", "Entrada" };

// fields: 14
pub const Entry = struct {
    open: bool = false,
    /// The transaction changed; null for a new one.
    editing: ?Id = null,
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
        self.account = account;
        self.day = shown(context.today);
        try self.description.set("");
        try self.note.set("");
        try self.installments.set("1");
    }

    /// The entry `id` of the statement of `account`: what it moves, between the account and the other side.
    pub fn change(self: *Entry, context: *const Context, account: Id, found: *const model.Transaction) !void {
        self.reopen();
        self.editing = found.id;
        self.day = shown(found.date);
        self.realized = found.realized;
        self.cents = found.amount().cents;
        for (found.legs) |leg| {
            const mine = context.chart().within(leg.account, account);
            if (mine) self.account = leg.account else self.other = leg.account;
            if (mine and leg.direction == .incoming) self.kind = 1;
        }
        try self.description.set(found.shown());
        try self.note.set(found.note orelse "");
        try self.installments.set("1");
    }

    /// The dialog and its calendar, over the screen; true when the book changed.
    pub fn build(self: *Entry, ui: *Ui, theme: *const themes.Theme, context: *Context) !bool {
        if (!self.open) return false;
        const title = if (self.editing == null) "Lançar" else "Editar lançamento";

        const dialogs = @import("infrastructure/ui/widgets/dialog.zig");
        if (try dialogs.begin(ui, theme, .{ .name = "entry" }, title, 760)) self.open = false;

        const tabs = @import("infrastructure/ui/widgets/tabs.zig");
        _ = try tabs.tabs(ui, theme, .{ .name = "kind" }, &kinds, &self.kind);
        try texts.label(ui, theme, .{ .name = "description_label" }, "Descrição", .{ .kind = .tag });
        const typed = try fields.field(ui, theme, .{ .name = "description" }, &self.description, .{ .placeholder = "Ex.: Mercado" });
        try self.figures(ui, theme);
        try self.sides(ui, theme, context);
        try texts.label(ui, theme, .{ .name = "note_label" }, "Observação", .{ .kind = .tag });
        _ = try fields.field(ui, theme, .{ .name = "note" }, &self.note, .{});

        const buttons = @import("infrastructure/ui/widgets/button.zig");
        _ = try buttons.checkbox(ui, theme, .{ .name = "realized" }, &self.realized, "Realizado");
        try dialogs.said(ui, theme, self.said.text());
        try dialogs.actions(ui, theme);
        if (try buttons.button(ui, theme, .{ .name = "cancel" }, "Cancelar", .{})) self.open = false;
        const saved = try buttons.button(ui, theme, .{ .name = "save" }, "Salvar", .{ .kind = .primary });
        try ui.close();
        try dialogs.end(ui);
        _ = try pickers.calendar(ui, theme, .{ .name = "calendar" }, &self.day, &self.picker);
        if (!saved and !typed.submitted) return false;
        return self.save(context);
    }

    /// Valor, data and parcelas in a row.
    fn figures(self: *Entry, ui: *Ui, theme: *const themes.Theme) !void {
        _ = try ui.open(.{ .name = "figures" }, .{ .axis = .row, .width = .{ .grow = 1 }, .gap = ui.px(theme.space.large) });
        try column(ui, theme, "value", "Valor");

        const moneys = @import("infrastructure/ui/widgets/money.zig");
        _ = try moneys.money(ui, theme, .{ .name = "value" }, &self.cents, .{ .width = .{ .fixed = ui.px(200) } });
        try ui.close();
        try column(ui, theme, "day", "Data");
        _ = try pickers.field(ui, theme, .{ .name = "day" }, self.day, &self.picker);
        try ui.close();
        if (self.editing == null) {
            try column(ui, theme, "plan", "Parcelas");
            _ = try fields.field(ui, theme, .{ .name = "installments" }, &self.installments, .{ .width = .{ .fixed = ui.px(80) } });
            try ui.close();
        }
        try ui.close();
    }

    /// The account and the category, side by side.
    fn sides(self: *Entry, ui: *Ui, theme: *const themes.Theme, context: *const Context) !void {
        _ = try ui.open(.{ .name = "sides" }, .{ .axis = .row, .width = .{ .grow = 1 }, .gap = ui.px(theme.space.large) });
        const titles = [2][]const u8{ "Conta", if (self.kind == 0) "Categoria (para onde vai)" else "Categoria (de onde vem)" };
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
        const missing = "Escolha a conta e a categoria.";
        const account = self.account orelse return self.refuse(missing);
        const other = self.other orelse return self.refuse(missing);
        const total = self.count() orelse return self.refuse("Parcelas: um número de 1 a 360.");
        const refused = try self.write(context, if (self.kind == 0) .{ account, other } else .{ other, account }, total);
        if (refused) |text| return self.refuse(text);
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

    /// Asks the ledger to move the value from `ends[0]` to `ends[1]`; the refusal in words, or null when written.
    fn write(self: *const Entry, context: *Context, ends: [2]Id, total: u16) !?[]const u8 {
        const io = context.book.io;
        const amount: money.Money = .of(@intCast(@abs(self.cents)));
        const legs = [2]model.Leg{
            .{ .id = ids.random(io), .account = ends[0], .direction = .outgoing, .amount = amount },
            .{ .id = ids.random(io), .account = ends[1], .direction = .incoming, .amount = amount },
        };
        const description, const note = .{ trimmed(&self.description), trimmed(&self.note) };
        const refused = if (self.editing) |id|
            try actions.changeTransaction(context.book, context.scratch, .{
                .id = id,
                .description = description,
                .note = note,
                .realized = self.realized,
                .legs = &legs,
                .source = .{ .random = io },
            })
        else
            try actions.createTransaction(context.book, context.scratch, .{
                .id = ids.random(io),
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
