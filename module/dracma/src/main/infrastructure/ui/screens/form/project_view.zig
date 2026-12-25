// imports: 16
//! The project chosen on Projetos: its group and name with what can be done to it (arquivar, editar, novo item; or
//! reabrir when archived, with why it is read only), Previsto, Consumido and Saldo in cards, then what each group of
//! expense expects and spent, and each item with what it expects, what it used and how many entries it has.
const std = @import("std");

const reports = @import("domain/projects/report.zig");
const Report = reports.Report;
const stores = @import("domain/projects/store.zig");
const date = @import("domain/shared/date.zig");
const ids = @import("domain/shared/id.zig");
const messages = @import("domain/shared/messages.zig");
const money = @import("domain/shared/money.zig");
const Money = money.Money;
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const Theme = themes.Theme;
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const cards = @import("infrastructure/ui/widgets/card.zig");
const lists = @import("infrastructure/ui/widgets/list.zig");
const tables = @import("infrastructure/ui/widgets/table.zig");
const texts = @import("infrastructure/ui/widgets/text.zig");

/// What was pressed on the project.
pub const Pressed = union(enum) { none, archive, reopen, edit, add, item: stores.Item };

/// The project shown and its report.
pub const Shown = struct { project: stores.Project, report: Report };

const group_columns = [_]tables.Column{
    .{ .title = messages.text("projects.ui.group") },
    .{ .title = messages.text("projects.ui.expected"), .width = .{ .fixed = 140 }, .alignment = .right },
    .{ .title = messages.text("projects.ui.used"), .width = .{ .fixed = 140 }, .alignment = .right },
    .{ .title = messages.text("projects.ui.balance"), .width = .{ .fixed = 140 }, .alignment = .right },
    .{ .title = messages.text("projects.ui.progress"), .width = .{ .fixed = 110 }, .alignment = .right },
};

const item_columns = [_]tables.Column{
    .{ .title = messages.text("projects.ui.item.description") },
    .{ .title = messages.text("projects.ui.item.category") },
    .{ .title = messages.text("projects.ui.item.expected"), .width = .{ .fixed = 140 }, .alignment = .right },
    .{ .title = messages.text("projects.ui.item.used"), .width = .{ .fixed = 140 }, .alignment = .right },
    .{ .title = messages.text("projects.ui.item.entries"), .width = .{ .fixed = 120 }, .alignment = .right },
};

/// What the project expects and what it spent, all its time.
pub const Summary = struct { expected: Money, spent: Money };

pub fn summary(found: Report) Summary {
    var spent: Money = .zero;
    for (found.groups) |group| spent = spent.plus(group.spent);
    return .{ .expected = found.expected, .spent = spent };
}

/// How far the project went: what it spent of what it expects, at most the whole.
pub fn part(figures: Summary) f32 {
    if (figures.expected.cents <= 0) return 0;
    const done = @as(f32, @floatFromInt(figures.spent.cents)) / @as(f32, @floatFromInt(figures.expected.cents));
    return std.math.clamp(done, 0, 1);
}

/// A thin bar filled to `done`.
pub fn bar(ui: *Ui, theme: *const Theme, key: uis.Key, done: f32) !void {
    const height = @max(ui.px(6), 1);
    _ = try ui.leaf(key, .{ .width = .{ .grow = 1 }, .height = .{ .fixed = height } });
    const radius: u16 = @intCast(@divFloor(height, 2));
    try ui.paint(.{ .fill = .{ .color = theme.palette.pressed, .radius = radius } });
    const span: uis.Span = .{ .left = 0, .top = 0, .right = done, .bottom = 1 };
    try ui.paint(.{ .patch = .{ .span = span, .color = theme.palette.accent, .radius = radius } });
}

pub const View = struct {
    groups: lists.Scroll = .{},
    items: lists.Scroll = .{},

    pub fn build(self: *View, ui: *Ui, theme: *const Theme, context: *Context, shown: Shown) !Pressed {
        const project = shown.project;
        const found = shown.report;
        const archived = context.book.ledger().projects.archived.get(project.id);
        _ = try ui.open(.{ .name = "detail" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = ui.px(theme.space.large) });
        var pressed = try head(ui, theme, context, project, archived);
        if (archived) |day| try banner(ui, theme, context, day);
        try figuresOf(ui, theme, context, found);
        try self.groupTable(ui, theme, context, found);
        if (try self.itemTable(ui, theme, context, found)) |item| pressed = .{ .item = item };
        try ui.close();
        return pressed;
    }

    fn groupTable(self: *View, ui: *Ui, theme: *const Theme, context: *Context, found: Report) !void {
        _ = try ui.open(.{ .name = "by_group" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = ui.px(theme.space.small) });
        try texts.label(ui, theme, .{ .name = "title" }, messages.text("projects.ui.spends"), .{ .kind = .strong });
        const range = try tables.begin(ui, theme, .{ .name = "groups" }, &group_columns, &self.groups, found.groups.len);
        for (found.groups[range.first..range.end], range.first..) |group, index| {
            _ = try tables.row(ui, theme, index, false);
            try tables.cell(ui, theme, &group_columns, 0, context.name(group.account));
            try tables.cell(ui, theme, &group_columns, 1, try context.amount(group.expected));
            try tables.cell(ui, theme, &group_columns, 2, try context.amount(group.spent));
            const left = group.expected.minus(group.spent);
            try tables.coloredCell(ui, theme, &group_columns, 3, try context.amount(left), tone(theme, left));
            try tables.cell(ui, theme, &group_columns, 4, try contexts.percent(context.scratch, group.spent.cents, group.expected.cents));
            try tables.endRow(ui);
        }
        try tables.end(ui);
        try ui.close();
    }

    // parameters: 5
    /// The item clicked.
    fn itemTable(self: *View, ui: *Ui, theme: *const Theme, context: *Context, found: Report) !?stores.Item {
        _ = try ui.open(.{ .name = "by_item" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = ui.px(theme.space.small) });
        try texts.label(ui, theme, .{ .name = "title" }, messages.text("projects.ui.items"), .{ .kind = .strong });
        var clicked: ?stores.Item = null;
        const range = try tables.begin(ui, theme, .{ .name = "items" }, &item_columns, &self.items, found.lines.len);
        for (found.lines[range.first..range.end], range.first..) |line, index| {
            if ((try tables.row(ui, theme, index, false)).clicked) clicked = line.item;
            try tables.cell(ui, theme, &item_columns, 0, line.item.description);
            try tables.cell(ui, theme, &item_columns, 1, context.name(line.item.account));
            try tables.cell(ui, theme, &item_columns, 2, try context.amount(line.item.expected));
            const over = tone(theme, line.item.expected.minus(line.used));
            try tables.coloredCell(ui, theme, &item_columns, 3, try context.amount(line.used), over);
            try tables.cell(ui, theme, &item_columns, 4, try std.fmt.allocPrint(context.scratch, "{d}", .{line.entries}));
            try tables.endRow(ui);
        }
        try tables.end(ui);
        try total(ui, theme, context, found);
        try ui.close();
        return clicked;
    }
};

fn tone(theme: *const Theme, left: Money) uis.Color {
    return if (left.cents < 0) theme.palette.negative else theme.palette.text;
}

/// The foot of the items: what they expect and used, under their columns.
fn total(ui: *Ui, theme: *const Theme, context: *Context, found: Report) !void {
    var used: Money = .zero;
    for (found.lines) |line| used = used.plus(line.used);
    const padding: uis.Insets = .symmetric(ui.px(theme.space.medium), 0);
    _ = try ui.open(.{ .name = "total" }, .{ .axis = .row, .width = .{ .grow = 1 }, .padding = padding });
    const strong: texts.Options = .{ .kind = .strong, .width = item_columns[0].size(ui) };
    try texts.label(ui, theme, .{ .index = 0 }, messages.text("projects.ui.total"), strong);
    try texts.label(ui, theme, .{ .index = 1 }, "", .{ .width = item_columns[1].size(ui) });
    for ([_]Money{ found.expected, used }, 2..) |value, index| {
        const options: texts.Options = .{ .kind = .strong, .width = item_columns[index].size(ui), .alignment = .right };
        try texts.label(ui, theme, .{ .index = index }, try context.amount(value), options);
    }
    const count = try std.fmt.allocPrint(context.scratch, "{d}", .{found.transactions});
    try texts.label(ui, theme, .{ .index = 4 }, count, .{ .kind = .strong, .width = item_columns[4].size(ui), .alignment = .right });
    try ui.close();
}

// parameters: 5
fn head(ui: *Ui, theme: *const Theme, context: *Context, project: stores.Project, archived: ?date.Date) !Pressed {
    _ = try ui.open(.{ .name = "head" }, .{ .axis = .row, .width = .{ .grow = 1 }, .cross = .center, .gap = ui.px(theme.space.medium) });
    _ = try ui.open(.{ .name = "names" }, .{ .width = .{ .grow = 1 } });
    try texts.label(ui, theme, .{ .name = "group" }, try captionOf(context, project), .{ .kind = .caption });
    try texts.label(ui, theme, .{ .name = "name" }, project.name, .{ .kind = .title });
    try ui.close();
    const pressed = try tools(ui, theme, archived != null);
    try ui.close();
    return pressed;
}

fn captionOf(context: *Context, project: stores.Project) ![]const u8 {
    const name = groupOf(&context.book.ledger().projects, project) orelse return messages.text("projects.ui.group.none");
    return messages.fill(context.scratch, "projects.ui.group.named", &.{.{ .name = "name", .value = .{ .text = name } }});
}

/// The name of the group of the project, if it has one.
pub fn groupOf(store: *const stores.Projects, project: stores.Project) ?[]const u8 {
    const found = if (project.group) |id| store.groups.get(id) else null;
    return if (found) |group| group.name else null;
}

/// Reabrir an archived project; arquivar, editar or add an item to an open one.
fn tools(ui: *Ui, theme: *const Theme, archived: bool) !Pressed {
    const buttons = @import("infrastructure/ui/widgets/button.zig");
    if (archived) {
        const reopened = try buttons.button(ui, theme, .{ .name = "reopen" }, messages.text("projects.ui.reopen"), .{ .kind = .primary });
        return if (reopened) .reopen else .none;
    }
    var pressed: Pressed = .none;
    if (try buttons.button(ui, theme, .{ .name = "archive" }, messages.text("projects.ui.archive"), .{})) pressed = .archive;
    if (try buttons.button(ui, theme, .{ .name = "edit" }, messages.text("projects.ui.edit"), .{})) pressed = .edit;
    if (try buttons.button(ui, theme, .{ .name = "add" }, messages.text("projects.ui.item.new"), .{ .kind = .primary })) pressed = .add;
    return pressed;
}

fn banner(ui: *Ui, theme: *const Theme, context: *Context, day: date.Date) !void {
    const when = try contexts.day(context.scratch, day);
    const text = try messages.fill(context.scratch, "projects.ui.banner.short", &.{.{ .name = "day", .value = .{ .text = when } }});
    const lines = messages.text("projects.ui.banner.lines");
    try cards.begin(ui, theme, .{ .name = "archived" }, .{});
    try texts.label(ui, theme, .{ .name = "text" }, text, .{ .kind = .strong, .width = .{ .grow = 1 } });
    try texts.label(ui, theme, .{ .name = "lines" }, lines, .{ .kind = .muted, .width = .{ .grow = 1 } });
    try cards.end(ui);
}

fn figuresOf(ui: *Ui, theme: *const Theme, context: *Context, found: Report) !void {
    const figures = summary(found);
    var used: usize = 0;
    for (found.lines) |line| used += @intFromBool(line.entries > 0);
    const left = figures.expected.minus(figures.spent);
    const items = try counted(context, found.lines.len, "projects.ui.items");
    const share = try contexts.percent(context.scratch, figures.spent.cents, figures.expected.cents);
    const spent = try messages.fill(context.scratch, "projects.ui.share", &.{.{ .name = "share", .value = .{ .text = share } }});
    const touched = try counted(context, used, "projects.ui.touched");
    _ = try ui.open(.{ .name = "figures" }, .{ .axis = .row, .width = .{ .grow = 1 }, .cross = .stretch, .gap = ui.px(theme.space.large) });
    const planned = messages.text("projects.ui.expected");
    try cards.stat(ui, theme, .{ .name = "expected" }, .{ .label = planned, .value = try context.amount(figures.expected), .note = items });
    const gone = messages.text("projects.ui.used");
    try cards.stat(ui, theme, .{ .name = "spent" }, .{ .label = gone, .value = try context.amount(figures.spent), .note = spent });
    const balance = messages.text("projects.ui.balance");
    const stat: cards.Stat = .{ .label = balance, .value = try context.amount(left), .color = tone(theme, left), .note = touched };
    try cards.stat(ui, theme, .{ .name = "left" }, stat);
    try ui.close();
}

/// The message `key` for one ("1 item") or for `count` ("3 itens").
fn counted(context: *Context, count: usize, comptime key: []const u8) ![]const u8 {
    const number: u32 = @intCast(count);
    if (count == 1) return messages.fill(context.scratch, key ++ ".one", &.{.{ .name = "count", .value = .{ .plain = number } }});
    return messages.fill(context.scratch, key ++ ".many", &.{.{ .name = "count", .value = .{ .plain = number } }});
}
