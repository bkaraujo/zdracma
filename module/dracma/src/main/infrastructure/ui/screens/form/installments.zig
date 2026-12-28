// imports: 16
//! Parcelamentos: the purchases in installments seen from the month of the top bar. Total do mês, what is left to pay
//! after it; the totals of the months ahead in bars; and each purchase, its card, which installment counts in the month
//! (with a bar of how far it went), its value and what is left. A click on the row opens the drawer of the entry.
const std = @import("std");

const plans = @import("domain/ledger/installment_plan.zig");
const Plan = plans.Plan;
const date = @import("domain/shared/date.zig");
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const messages = @import("domain/shared/messages.zig");
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const removals = @import("infrastructure/ui/screens/dialog/entry_removal.zig");
const drawers = @import("infrastructure/ui/screens/dialog/statement_drawer.zig");
const books = @import("infrastructure/ui/shell/book.zig");
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const cards = @import("infrastructure/ui/widgets/card.zig");
const lists = @import("infrastructure/ui/widgets/list.zig");
const tables = @import("infrastructure/ui/widgets/table.zig");
const texts = @import("infrastructure/ui/widgets/text.zig");

const columns = [_]tables.Column{
    .{ .title = messages.text("installments.column.purchase"), .width = .{ .grow = 200 } },
    .{ .title = messages.text("installments.column.card"), .width = .{ .upto = .{ .most = 180, .weight = 150 } } },
    .{ .title = messages.text("installments.column.installment"), .width = .{ .upto = .{ .most = 200, .weight = 170 } } },
    .{ .title = messages.text("entry.ui.value"), .width = .{ .upto = .{ .most = 130, .weight = 130 } }, .alignment = .right },
    .{ .title = messages.text("installments.column.remaining"), .width = .{ .upto = .{ .most = 130, .weight = 130 } }, .alignment = .right },
};

/// How many months the bars show, the month of the top bar first.
pub const ahead = 9;

/// What `Computed` depends on: the ledger read and its version, and the month of the top bar.
const Key = struct { book: books.Stamp, period: date.YearMonth };

/// What the screen computes of the ledger. Each month reads all of its purchases, and each event draws a frame: it is
/// kept until what it depends on changes.
const Computed = struct {
    arena: std.heap.ArenaAllocator,
    key: ?Key = null,
    month: plans.Month = .{ .plans = &.{} },
    /// The months ahead, the one of the top bar first: their names and totals, in cents.
    labels: [ahead][]const u8 = @splat(""),
    totals: [ahead]i64 = @splat(0),
};

pub const Installments = struct {
    scroll: lists.Scroll = .{},
    drawer: drawers.Drawer,
    removal: removals.Removal = .{},
    computed: Computed,

    pub fn init(gpa: std.mem.Allocator) Installments {
        return .{ .drawer = .init(gpa), .computed = .{ .arena = .init(gpa) } };
    }

    pub fn deinit(self: *Installments) void {
        self.drawer.deinit();
        self.computed.arena.deinit();
    }

    /// When the drawer wants its next frame while it moves.
    pub fn wake(self: *const Installments, now: i64) ?i64 {
        return self.drawer.wake(now);
    }

    pub fn build(self: *Installments, ui: *Ui, theme: *const themes.Theme, context: *Context) !void {
        const computed = try self.compute(context);
        const month = computed.month;
        _ = try ui.open(.{ .name = "screen" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = ui.px(theme.space.large) });
        _ = try ui.open(.{ .name = "figures" }, .{ .axis = .row, .width = .{ .grow = 1 }, .cross = .stretch, .gap = ui.px(theme.space.large) });
        try cards.stat(ui, theme, .{ .name = "total" }, .{ .label = messages.text("installments.total"), .value = try context.amount(month.total) });
        try cards.stat(ui, theme, .{ .name = "after" }, .{
            .label = messages.text("installments.after"),
            .value = try context.amount(month.remaining),
        });
        try ui.close();
        try months(ui, theme, computed);
        try self.table(ui, theme, context, month.plans);
        try ui.close();
    }

    /// As kept, or computed again when the ledger or the month changed.
    fn compute(self: *Installments, context: *const Context) !*const Computed {
        const key: Key = .{ .book = context.book.stamp(), .period = context.period };
        const kept = &self.computed;
        if (kept.key) |old| {
            if (std.meta.eql(old, key)) return kept;
        }
        kept.key = null;
        _ = kept.arena.reset(.retain_capacity);
        const arena = kept.arena.allocator();
        kept.month = try plans.of(context.book.ledger(), arena, context.period);
        for (&kept.labels, &kept.totals, 0..) |*label, *total, index| {
            const month = date.plus(context.period, @intCast(index));
            label.* = try contexts.short(arena, month);
            total.* = if (index == 0) kept.month.total.cents else (try plans.of(context.book.ledger(), arena, month)).total.cents;
        }
        kept.key = key;
        return kept;
    }

    pub fn overlays(self: *Installments, ui: *Ui, theme: *const themes.Theme, context: *Context) !void {
        try self.drawer.build(ui, theme, context, &self.removal);
        if (try self.removal.build(ui, theme, context)) {
            self.drawer.close();
            context.book.say(messages.text("entry.ui.removed"));
        }
    }

    // parameters: 5
    fn table(self: *Installments, ui: *Ui, theme: *const themes.Theme, context: *Context, found: []const Plan) !void {
        var shown: std.ArrayList(Plan) = .empty;
        for (found) |plan| {
            if (context.matches(plan.transaction.shown())) try shown.append(context.scratch, plan);
        }
        if (shown.items.len == 0) {
            const text = messages.text("installments.none");
            return texts.label(ui, theme, .{ .name = "none" }, text, .{ .kind = .muted });
        }
        const range = try tables.begin(ui, theme, .{ .name = "plans" }, &columns, &self.scroll, shown.items.len);
        for (shown.items[range.first..range.end], range.first..) |*plan, index| {
            const open = if (self.drawer.shown) |id| ids.eql(id, plan.transaction.id) else false;
            const state = try tables.row(ui, theme, index, open);
            try row(ui, theme, context, plan.*);
            try tables.endRow(ui);
            if (state.clicked) try self.drawer.show(context, &plan.transaction, false);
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
    _ = try ui.open(.{ .index = 2 }, .{ .axis = .row, .width = columns[2].size(ui), .cross = .center, .gap = ui.px(theme.space.medium) });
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

/// The totals of the months ahead, in bars.
fn months(ui: *Ui, theme: *const themes.Theme, computed: *const Computed) !void {
    try cards.begin(ui, theme, .{ .name = "ahead" }, .{});
    try texts.label(ui, theme, .{ .name = "label" }, messages.text("installments.ahead"), .{ .kind = .caption, .width = .{ .grow = 1 } });

    const charts = @import("infrastructure/ui/widgets/chart.zig");
    try charts.bars(ui, theme, .{ .name = "bars" }, &computed.labels, &computed.totals, theme.palette.accent);
    try cards.end(ui);
}
