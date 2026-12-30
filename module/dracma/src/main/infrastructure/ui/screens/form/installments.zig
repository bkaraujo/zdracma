// imports: 16
//! Parcelamentos: the purchases in installments seen from the month of the top bar. Total do mês, what is left to pay
//! after it; the totals of the months ahead in bars; and each purchase, its card, which installment counts in the month
//! (with a bar of how far it went), its value and what is left. A click on the row opens the drawer of the entry.
//! It only draws the report of Parcelamentos (`reported.zig`): in the client mode the server computes it.
const std = @import("std");

const entries = @import("application/usecases/entries_use_case.zig");
const Purchase = entries.Purchase;
const messages = @import("domain/shared/messages.zig");
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const removals = @import("infrastructure/ui/screens/dialog/entry_removal.zig");
const drawers = @import("infrastructure/ui/screens/dialog/statement_drawer.zig");
const reported = @import("infrastructure/ui/screens/form/reported.zig");
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const cards = @import("infrastructure/ui/widgets/card.zig");
const lists = @import("infrastructure/ui/widgets/list.zig");
const tables = @import("infrastructure/ui/widgets/table.zig");
const texts = @import("infrastructure/ui/widgets/text.zig");

/// The columns of the purchases, by the indexes `row` and `progress` use.
const columns = [_]tables.Column{
    .{ .title = messages.text("installments.column.purchase"), .width = .{ .grow = 200 } },
    .{ .title = messages.text("installments.column.card"), .width = .{ .upto = .{ .most = 180, .weight = 150 } } },
    .{ .title = messages.text("installments.column.installment"), .width = .{ .upto = .{ .most = 200, .weight = 170 } } },
    .{ .title = messages.text("entry.ui.value"), .width = .{ .upto = .{ .most = 130, .weight = 130 } }, .alignment = .right },
    .{ .title = messages.text("installments.column.remaining"), .width = .{ .upto = .{ .most = 130, .weight = 130 } }, .alignment = .right },
};

/// The state of the screen: its report, how far the table is scrolled, and the drawer of the entry clicked.
pub const Installments = struct {
    scroll: lists.Scroll = .{},
    drawer: drawers.Drawer,
    removal: removals.Removal = .{},
    report: reported.Reported,

    pub fn init(gpa: std.mem.Allocator) Installments {
        return .{ .drawer = .init(gpa), .report = .init(gpa) };
    }

    pub fn deinit(self: *Installments) void {
        self.drawer.deinit();
        self.report.deinit();
    }

    /// When the drawer wants its next frame while it moves.
    pub fn wake(self: *const Installments, now: i64) ?i64 {
        return self.drawer.wake(now);
    }

    pub fn build(self: *Installments, ui: *Ui, theme: *const themes.Theme, context: *Context) !void {
        const found = try self.report.get(context, .{ .installments = context.period });
        _ = try ui.open(.{ .name = "screen" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = ui.px(theme.space.large) });
        const view = switch (found) {
            .ready => |report| &report.installments,
            else => {
                try reported.placeholder(ui, theme, found);
                return ui.close();
            },
        };
        _ = try ui.open(.{ .name = "figures" }, .{ .axis = .row, .width = .{ .grow = 1 }, .cross = .stretch, .gap = ui.px(theme.space.large) });
        try cards.stat(ui, theme, .{ .name = "total" }, .{ .label = messages.text("installments.total"), .value = try context.amount(view.total) });
        try cards.stat(ui, theme, .{ .name = "after" }, .{
            .label = messages.text("installments.after"),
            .value = try context.amount(view.remaining),
        });
        try ui.close();
        try months(ui, theme, context, view);
        try self.table(ui, theme, context, view.purchases);
        try ui.close();
    }

    pub fn overlays(self: *Installments, ui: *Ui, theme: *const themes.Theme, context: *Context) !void {
        try self.drawer.build(ui, theme, context, &self.removal);
        if (try self.removal.build(ui, theme, context)) {
            self.drawer.close();
            context.book.say(messages.text("entry.ui.removed"));
        }
    }

    // parameters: 5
    fn table(self: *Installments, ui: *Ui, theme: *const themes.Theme, context: *Context, found: []const Purchase) !void {
        var shown: std.ArrayList(Purchase) = .empty;
        for (found) |purchase| {
            if (context.matches(purchase.name)) try shown.append(context.scratch, purchase);
        }
        if (shown.items.len == 0) {
            const text = messages.text("installments.none");
            return texts.label(ui, theme, .{ .name = "none" }, text, .{ .kind = .muted });
        }
        const range = try tables.begin(ui, theme, .{ .name = "plans" }, &columns, &self.scroll, shown.items.len);

        const ids = @import("domain/shared/id.zig");
        for (shown.items[range.first..range.end], range.first..) |purchase, index| {
            const open = if (self.drawer.shown) |id| ids.eql(id, purchase.transaction) else false;
            const state = try tables.row(ui, theme, index, open);
            try row(ui, theme, context, purchase);
            try tables.endRow(ui);
            if (state.clicked) self.drawer.open(context, purchase.transaction);
        }
        try tables.end(ui);
    }
};

fn row(ui: *Ui, theme: *const themes.Theme, context: *Context, purchase: Purchase) !void {
    try tables.cell(ui, theme, &columns, 0, purchase.name);
    try tables.cell(ui, theme, &columns, 1, purchase.card);
    try progress(ui, theme, context, purchase);
    try tables.cell(ui, theme, &columns, 3, try context.amount(purchase.value));
    try tables.cell(ui, theme, &columns, 4, try context.amount(purchase.remaining));
}

/// "3/10" and a bar of how far the purchase went.
fn progress(ui: *Ui, theme: *const themes.Theme, context: *Context, purchase: Purchase) !void {
    _ = try ui.open(.{ .index = 2 }, .{ .axis = .row, .width = columns[2].size(ui), .cross = .center, .gap = ui.px(theme.space.medium) });
    const text = try std.fmt.allocPrint(context.scratch, "{d}/{d}", .{ purchase.number, purchase.count });
    try texts.label(ui, theme, .{ .name = "count" }, text, .{ .width = .{ .fixed = ui.px(56) } });
    const height = @max(ui.px(6), 1);
    _ = try ui.leaf(.{ .name = "bar" }, .{ .width = .{ .grow = 1 }, .height = .{ .fixed = height } });
    const radius: u16 = @intCast(@divFloor(height, 2));
    try ui.paint(.{ .fill = .{ .color = theme.palette.pressed, .radius = radius } });
    const part = @as(f32, @floatFromInt(purchase.progress)) / 10_000;
    try ui.paint(.{ .patch = .{ .span = .{ .left = 0, .top = 0, .right = part, .bottom = 1 }, .color = theme.palette.accent, .radius = radius } });
    try ui.close();
}

/// The totals of the months ahead, the one of the top bar first, in bars.
fn months(ui: *Ui, theme: *const themes.Theme, context: *const Context, view: *const entries.Installments) !void {
    const labels = try context.scratch.alloc([]const u8, view.months.len);
    const totals = try context.scratch.alloc(i64, view.months.len);
    for (view.months, labels, totals) |month, *label, *total| {
        label.* = try contexts.short(context.scratch, month.month);
        total.* = month.total.cents;
    }
    try cards.begin(ui, theme, .{ .name = "ahead" }, .{});
    try texts.label(ui, theme, .{ .name = "label" }, messages.text("installments.ahead"), .{ .kind = .caption, .width = .{ .grow = 1 } });

    const charts = @import("infrastructure/ui/widgets/chart.zig");
    try charts.bars(ui, theme, .{ .name = "bars" }, labels, totals, theme.palette.accent);
    try cards.end(ui);
}
