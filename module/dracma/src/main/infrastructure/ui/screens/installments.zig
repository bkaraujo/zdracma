// imports: 13
//! Parcelamentos: the purchases in installments seen from the month of the top bar. Total do mês, what is left to pay
//! after it and what each card takes; the totals of the months ahead in bars; and each purchase, its card, which
//! installment counts in the month (with a bar of how far it went), its value and what is left.
const std = @import("std");

const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const plans = @import("domain/ledger/installment_plan.zig");
const Plan = plans.Plan;
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const cards = @import("infrastructure/ui/widgets/card.zig");
const lists = @import("infrastructure/ui/widgets/list.zig");
const tables = @import("infrastructure/ui/widgets/table.zig");
const texts = @import("infrastructure/ui/widgets/text.zig");

const columns = [_]tables.Column{
    .{ .title = "Compra" },
    .{ .title = "Cartão", .width = .{ .fixed = 180 } },
    .{ .title = "Parcela", .width = .{ .fixed = 200 } },
    .{ .title = "Valor", .width = .{ .fixed = 130 }, .alignment = .right },
    .{ .title = "Restante", .width = .{ .fixed = 130 }, .alignment = .right },
};

/// How many months the bars show, the month of the top bar first.
pub const ahead = 9;

pub const Installments = struct {
    scroll: lists.Scroll = .{},

    pub fn build(self: *Installments, ui: *Ui, theme: *const themes.Theme, context: *Context) !void {
        const month = try plans.of(context.book.ledger(), context.scratch, context.period);
        _ = try ui.open(.{ .name = "screen" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = ui.px(theme.space.large) });
        _ = try ui.open(.{ .name = "figures" }, .{ .axis = .row, .width = .{ .grow = 1 }, .cross = .stretch, .gap = ui.px(theme.space.large) });
        try cards.stat(ui, theme, .{ .name = "total" }, .{ .label = "Total do mês", .value = try context.amount(month.total) });
        try cards.stat(ui, theme, .{ .name = "after" }, .{ .label = "A pagar depois", .value = try context.amount(month.remaining) });
        try byCard(ui, theme, context, month.plans);
        try ui.close();
        try months(ui, theme, context);
        try self.table(ui, theme, context, month.plans);
        try ui.close();
    }

    // parameters: 5
    fn table(self: *Installments, ui: *Ui, theme: *const themes.Theme, context: *Context, found: []const Plan) !void {
        var shown: std.ArrayList(Plan) = .empty;
        for (found) |plan| {
            if (context.matches(plan.transaction.shown())) try shown.append(context.scratch, plan);
        }
        if (shown.items.len == 0) {
            const text = "Nenhuma parcela neste mês.";
            return texts.label(ui, theme, .{ .name = "none" }, text, .{ .kind = .muted });
        }
        const range = try tables.begin(ui, theme, .{ .name = "plans" }, &columns, &self.scroll, shown.items.len);
        for (shown.items[range.first..range.end], range.first..) |plan, index| {
            _ = try tables.row(ui, theme, index, false);
            try row(ui, theme, context, plan);
            try tables.endRow(ui);
        }
        try tables.end(ui);
    }
};

fn row(ui: *Ui, theme: *const themes.Theme, context: *Context, plan: Plan) !void {
    try tables.cell(ui, theme, &columns, 0, plan.transaction.shown());
    try tables.cell(ui, theme, &columns, 1, context.name(cardOf(plan)));
    try progress(ui, theme, context, plan);
    try tables.cell(ui, theme, &columns, 3, try context.amount(plan.amount));
    try tables.cell(ui, theme, &columns, 4, try context.amount(plan.after));
}

/// "3/10" and a bar of how far the purchase went.
fn progress(ui: *Ui, theme: *const themes.Theme, context: *Context, plan: Plan) !void {
    const count = plan.transaction.installments;
    _ = try ui.open(.{ .index = 2 }, .{ .axis = .row, .width = columns[2].width, .cross = .center, .gap = ui.px(theme.space.medium) });
    const text = try std.fmt.allocPrint(context.scratch, "{d}/{d}", .{ plan.number, count });
    try texts.label(ui, theme, .{ .name = "count" }, text, .{ .width = .{ .fixed = ui.px(56) } });
    const height = @max(ui.px(6), 1);
    _ = try ui.leaf(.{ .name = "bar" }, .{ .width = .{ .grow = 1 }, .height = .{ .fixed = height } });
    const radius: u16 = @intCast(@divFloor(height, 2));
    try ui.paint(.{ .fill = .{ .color = theme.palette.pressed, .radius = radius } });
    const part = @as(f32, @floatFromInt(plan.number)) / @as(f32, @floatFromInt(@max(count, 1)));
    try ui.paint(.{ .patch = .{ .span = .{ .left = 0, .top = 0, .right = part, .bottom = 1 }, .color = theme.palette.accent, .radius = radius } });
    try ui.close();
}

/// The account the installment leaves: the card.
fn cardOf(plan: Plan) Id {
    for (plan.transaction.legs) |leg| {
        if (leg.kind == .purchase and leg.direction == .outgoing and leg.number() == plan.number) return leg.account;
    }
    return @splat(0);
}

/// What the installments of the month take from each card.
fn byCard(ui: *Ui, theme: *const themes.Theme, context: *Context, found: []const Plan) !void {
    const money = @import("domain/shared/money.zig");
    var totals: std.AutoArrayHashMapUnmanaged(Id, money.Money) = .empty;
    for (found) |plan| {
        const entry = try totals.getOrPutValue(context.scratch, cardOf(plan), .zero);
        entry.value_ptr.* = entry.value_ptr.plus(plan.amount);
    }
    try cards.begin(ui, theme, .{ .name = "cards" }, .{});
    try texts.label(ui, theme, .{ .name = "label" }, "Por cartão", .{ .kind = .caption, .width = .{ .grow = 1 } });
    for (totals.keys(), totals.values(), 0..) |id, total, index| {
        _ = try ui.open(.{ .index = index }, .{ .axis = .row, .width = .{ .grow = 1 }, .gap = ui.px(theme.space.medium) });
        try texts.label(ui, theme, .{ .name = "name" }, context.name(id), .{ .width = .{ .grow = 1 } });
        try texts.label(ui, theme, .{ .name = "value" }, try context.amount(total), .{ .kind = .strong });
        try ui.close();
    }
    if (totals.count() == 0) try texts.label(ui, theme, .{ .name = "none" }, "Nenhum cartão", .{ .kind = .muted });
    try cards.end(ui);
}

/// The totals of the months ahead, in bars.
fn months(ui: *Ui, theme: *const themes.Theme, context: *Context) !void {
    var labels: [ahead][]const u8 = undefined;
    var values: [ahead]i64 = undefined;

    const date = @import("domain/shared/date.zig");
    for (0..ahead) |index| {
        const month = date.plus(context.period, @intCast(index));
        labels[index] = try contexts.short(context.scratch, month);
        values[index] = (try plans.of(context.book.ledger(), context.scratch, month)).total.cents;
    }
    try cards.begin(ui, theme, .{ .name = "ahead" }, .{});
    try texts.label(ui, theme, .{ .name = "label" }, "Próximos meses", .{ .kind = .caption, .width = .{ .grow = 1 } });

    const charts = @import("infrastructure/ui/widgets/chart.zig");
    try charts.bars(ui, theme, .{ .name = "bars" }, &labels, &values, theme.palette.accent);
    try cards.end(ui);
}
