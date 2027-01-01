//! The functions of `screens/dialog/entry_edit`; the types name the ones that are their methods.
const std = @import("std");

const date = @import("commons/time.zig").date;
const lines = @import("domain/ledger.zig").transaction.lines;
const model = @import("domain/ledger.zig").transaction;
const Transaction = model.Transaction;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const messages = @import("domain/shared.zig").messages;
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const types = @import("infrastructure/ui/screens/dialog/entry_edit/types.zig");
const Choices = types.Choices;
const Edit = types.Edit;
const List = types.List;
const Row = types.Row;
const themes = @import("infrastructure/ui/toolkit.zig").theme;
const uis = @import("infrastructure/ui/toolkit.zig").ui;
const Ui = uis.Ui;
const dropdowns = @import("infrastructure/ui/widgets.zig").dropdown;
const editors = @import("infrastructure/ui/widgets.zig").editor;
const fields = @import("infrastructure/ui/widgets.zig").field;
const pickers = @import("infrastructure/ui/widgets.zig").picker;

/// The columns of a line, logical pixels; Saída and Entrada share what is left.
pub const widths = struct {
    pub const day = 112;
    pub const installment = 60;
    pub const memo = 110;
    pub const project = 140;
    pub const value = 120;
    pub const actions = 84;
};

pub fn init(gpa: std.mem.Allocator) Edit {
    return .{ .gpa = gpa, .title = .init(gpa), .note = .init(gpa) };
}

pub fn deinit(self: *Edit) void {
    self.clear();
    self.rows.deinit(self.gpa);
    self.title.deinit();
    self.note.deinit();
}

pub fn editing(self: *const Edit) bool {
    return self.id != null;
}

/// Back to showing: the rows go.
pub fn clear(self: *Edit) void {
    for (self.rows.items) |*row| row.deinit();
    self.rows.clearRetainingCapacity();
    self.id = null;
    self.picker.open = false;
}

/// Edits `found`, its lines as they are.
pub fn start(self: *Edit, context: *const Context, found: *const Transaction) !void {
    self.clear();
    try self.title.set(found.shown());
    try self.note.set(found.note orelse "");
    self.realized = found.realized;
    self.installed = found.installed();
    for (try lines.of(context.scratch, found.*, .purchase)) |line| {
        const day = lines.day(found.*, line);
        try self.rows.ensureUnusedCapacity(self.gpa, 1);
        self.rows.appendAssumeCapacity(try .init(self.gpa, line, day, context.ledger().isClosed(day)));
    }
    self.id = found.id;
}

/// Takes row `index` out.
pub fn drop(self: *Edit, index: usize) void {
    if (index >= self.rows.items.len) return;
    var row = self.rows.orderedRemove(index);
    row.deinit();
}

/// A new line, empty, on `day`.
pub fn add(self: *Edit, day: date.Date) !void {
    const line: lines.Line = .{ .from = @splat(0), .to = @splat(0), .amount = .zero };
    try self.rows.ensureUnusedCapacity(self.gpa, 1);
    var row: Row = try .init(self.gpa, line, day, false);
    row.from = null;
    row.to = null;
    self.rows.appendAssumeCapacity(row);
}

/// The list `which` of row `index` opens (Vincular opens the project's).
pub fn reveal(self: *Edit, index: usize, which: List) void {
    if (index >= self.rows.items.len) return;
    const list = &self.rows.items[index].lists[@backingInt(which)];
    list.reset();
    list.open = true;
    list.fresh = true;
}

/// Escape closes an open list or the calendar before the drawer takes it; true when something was open.
pub fn dismiss(self: *Edit, ui: *Ui) bool {
    if (self.picker.open) return true;
    for (self.rows.items) |*row| {
        for (&row.lists) |*list| {
            if (dropdowns.dismiss(ui, list)) return true;
        }
    }
    return false;
}

/// The title, as a field.
pub fn header(self: *Edit, ui: *Ui, theme: *const themes.Theme) !void {
    const options: fields.Options = .{ .placeholder = messages.text("entry.ui.title.hint"), .width = .{ .grow = 1 } };
    _ = try fields.field(ui, theme, .{ .name = "title" }, &self.title, options);
}

/// The cells of row `index`, in a row the caller opened.
pub fn cells(self: *Edit, ui: *Ui, theme: *const themes.Theme, context: *const Context, index: usize) !void {
    const row = &self.rows.items[index];
    _ = try ui.open(.{ .name = "when" }, .{ .width = .{ .fixed = ui.px(widths.day) } });
    if (try pickers.field(ui, theme, .{ .name = "day" }, row.day, &self.picker)) self.picking = index;
    try ui.close();
    const small: uis.Size = .{ .fixed = ui.px(widths.installment) };
    _ = try fields.field(ui, theme, .{ .name = "installment" }, &row.installment, .{ .width = small, .placeholder = "—" });
    const accounts = try accountsOf(context);
    try choose(ui, theme, .{ .name = "from" }, &row.lists[0], accounts, row.from);
    try choose(ui, theme, .{ .name = "to" }, &row.lists[1], accounts, row.to);
    _ = try fields.field(ui, theme, .{ .name = "memo" }, &row.memo, .{ .width = .{ .fixed = ui.px(widths.memo) }, .placeholder = "—" });
    _ = try ui.open(.{ .name = "project" }, .{ .width = .{ .fixed = ui.px(widths.project) } });
    const items = try itemsOf(context);
    const shown_item: dropdowns.Shown = .{ .chosen = indexOf(items, row.line.item) orelse 0, .options = items.options, .placeholder = "—" };
    _ = try dropdowns.field(ui, theme, .{ .name = "list" }, &row.lists[2], shown_item);
    try ui.close();

    const moneys = @import("infrastructure/ui/widgets.zig").money;
    _ = try moneys.money(ui, theme, .{ .name = "value" }, &row.cents, .{ .width = .{ .fixed = ui.px(widths.value) } });
}

/// The lists and the calendar, over the drawer.
pub fn popups(self: *Edit, ui: *Ui, theme: *const themes.Theme, context: *const Context) !void {
    const accounts = try accountsOf(context);
    const items = try itemsOf(context);
    for (self.rows.items, 0..) |*row, index| {
        _ = try ui.open(.{ .index = index }, .{ .layer = true });
        if (try dropdowns.popup(ui, theme, .{ .name = "from" }, &row.lists[0], offer(accounts))) |at| row.from = accounts.ids[at];
        if (try dropdowns.popup(ui, theme, .{ .name = "to" }, &row.lists[1], offer(accounts))) |at| row.to = accounts.ids[at];
        if (try dropdowns.popup(ui, theme, .{ .name = "project" }, &row.lists[2], offer(items))) |at| row.line.item = items.ids[at];
        try ui.close();
    }
    if (self.picking >= self.rows.items.len) return;
    const row = &self.rows.items[self.picking];
    if (!try pickers.calendar(ui, theme, .{ .name = "calendar" }, &row.day, &self.picker) or self.installed) return;
    // Paid at once, every line is of the day of the purchase.
    for (self.rows.items) |*each| each.day = row.day;
}

/// Writes the entry `id`, the one edited; the refusal in words, or null when written.
pub fn save(self: *Edit, context: *Context, id: Id) !?[]const u8 {
    var sent: std.ArrayList(lines.Line) = .empty;

    const money = @import("domain/shared.zig").money;
    for (self.rows.items) |*row| {
        if (row.locked) {
            try sent.append(context.scratch, row.kept());
            continue;
        }
        const from = row.from orelse return messages.text("entry.ui.legs.sides");
        const to = row.to orelse return messages.text("entry.ui.legs.sides");
        if (row.cents <= 0) return messages.text("entry.ui.legs.value");
        var line = row.line;
        line.from = from;
        line.to = to;
        line.amount = money.Money.of(row.cents);
        line.due = row.day;
        line.installment = numberOf(&row.installment);
        const memo = std.mem.trim(u8, row.memo.slice(), " ");
        line.memo = if (memo.len == 0) null else try context.scratch.dupe(u8, memo);
        try sent.append(context.scratch, line);
    }
    const source: ids.Source = .{ .random = context.book.io };
    const note = std.mem.trim(u8, self.note.slice(), " ");

    const writes = @import("infrastructure/ui/screens/entry_writes.zig");
    const refused = try writes.change(context, .{
        .id = id,
        .description = std.mem.trim(u8, self.title.slice(), " "),
        .note = if (note.len == 0) null else note,
        .realized = self.realized,
        .date = if (!self.installed and self.rows.items.len > 0) self.rows.items[0].day else null,
        .legs = try lines.legsOf(context.scratch, sent.items, source),
        .source = source,
    });
    return if (refused) |found| try context.refusal(found) else null;
}

fn offer(choices: Choices) dropdowns.Offer {
    return .{ .options = choices.options, .none = messages.text("entry.ui.choose.none"), .levels = choices.levels };
}

// parameters: 6
fn choose(ui: *Ui, theme: *const themes.Theme, key: uis.Key, list: *dropdowns.Dropdown, choices: Choices, chosen: ?Id) !void {
    const at = indexOf(choices, chosen);
    _ = try dropdowns.field(ui, theme, key, list, .{ .chosen = at, .options = choices.options, .placeholder = messages.text("entry.ui.choose") });
}

fn indexOf(choices: Choices, chosen: ?Id) ?usize {
    const wanted = chosen orelse return null;
    for (choices.ids, 0..) |id, index| {
        const each = id orelse continue;
        if (ids.eql(each, wanted)) return index;
    }
    return null;
}

/// The accounts, in the tree's order, indented by depth; only those of the third level may be picked.
fn accountsOf(context: *const Context) !Choices {
    const chart = context.chart();
    var options: std.ArrayList(dropdowns.Option) = .empty;
    var found: std.ArrayList(?Id) = .empty;
    for (try chart.ordered(context.scratch, try chart.rootIds(context.scratch))) |id| {
        const account = chart.get(id);
        if (account.inactive) continue;
        try options.append(context.scratch, .{ .text = context.name(id), .depth = context.depth(id), .pickable = chart.pickable(account) });
        try found.append(context.scratch, id);
    }
    return .{ .options = options.items, .ids = found.items, .levels = true };
}

// coverage: off
/// None, then the items of the open projects: "Projeto · Item" (an item's project is always there). An archived one takes
/// no entry.
fn itemsOf(context: *const Context) !Choices {
    const projects = &context.ledger().projects;
    var options: std.ArrayList(dropdowns.Option) = .empty;
    var found: std.ArrayList(?Id) = .empty;
    try options.append(context.scratch, .{ .text = "—" });
    try found.append(context.scratch, null);
    for (projects.items.values()) |item| {
        const project = projects.projects.get(item.project) orelse continue;
        if (projects.isArchived(project.id)) continue;
        const text = try std.fmt.allocPrint(context.scratch, "{s} · {s}", .{ project.name, item.description });
        try options.append(context.scratch, .{ .text = text, .depth = 1 });
        try found.append(context.scratch, item.id);
    }
    return .{ .options = options.items, .ids = found.items };
}

/// The installment typed; null when blank or not a number from 1.
fn numberOf(editor: *const editors.Editor) ?u16 {
    const text = std.mem.trim(u8, editor.slice(), " ");
    const value = std.fmt.parseInt(u16, text, 10) catch return null;
    return if (value >= 1) value else null;
}
