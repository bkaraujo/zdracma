//! The money widgets on one page of the gallery, with made-up numbers: an amount, a date, budgets and two charts.
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const dates = @import("infrastructure/ui/widgets/date.zig");
const pickers = @import("infrastructure/ui/widgets/picker.zig");

const months = @import("infrastructure/ui/screens/context.zig").months[6..].*;
const balance = [_]i64{ 120_000, -45_000, 80_000, 210_000, -15_000, 95_000 };
const income = [_]i64{ 850_000, 850_000, 910_000, 850_000, 870_000, 1_240_000 };
const spending = [_]i64{ 730_000, 895_000, 830_000, 640_000, 885_000, 1_145_000 };

pub const Finances = struct {
    amount: i64 = -12_345,
    date: dates.Date = .{ .year = 2026, .month = 12, .day = 15 },
    picker: pickers.Picker = .{},

    pub fn build(self: *Finances, ui: *Ui, theme: *const themes.Theme) !void {
        _ = try ui.open(.{ .name = "finances" }, .{ .width = .{ .grow = 1 }, .gap = ui.px(theme.space.large) });
        _ = try ui.open(.{ .name = "entry" }, .{ .axis = .row, .gap = ui.px(theme.space.medium), .cross = .center });

        const texts = @import("infrastructure/ui/widgets/text.zig");

        const messages = @import("domain/shared/messages.zig");
        try texts.label(ui, theme, .{ .name = "amount_label" }, messages.text("entry.ui.value"), .{ .kind = .caption });

        const moneys = @import("infrastructure/ui/widgets/money.zig");
        _ = try moneys.money(ui, theme, .{ .name = "amount" }, &self.amount, .{ .width = .{ .fixed = ui.px(180) } });
        try texts.label(ui, theme, .{ .name = "date_label" }, messages.text("entry.ui.date"), .{ .kind = .caption });
        _ = try pickers.field(ui, theme, .{ .name = "date" }, self.date, &self.picker);
        try ui.close();

        const budgets = @import("infrastructure/ui/widgets/budget.zig");
        try budgets.budget(ui, theme, .{ .name = "food" }, messages.text("entry.ui.demo.food"), .{ .spent = 61_000, .limit = 120_000 });
        try budgets.budget(ui, theme, .{ .name = "transport" }, messages.text("entry.ui.demo.transport"), .{ .spent = 41_500, .limit = 50_000 });
        try budgets.budget(ui, theme, .{ .name = "leisure" }, messages.text("entry.ui.demo.leisure"), .{ .spent = 38_000, .limit = 30_000 });
        _ = try ui.open(.{ .name = "charts" }, .{ .axis = .row, .width = .{ .grow = 1 }, .gap = ui.px(theme.space.huge) });

        const charts = @import("infrastructure/ui/widgets/chart.zig");
        try charts.bars(ui, theme, .{ .name = "balance" }, &months, &balance, null);
        const series = [_]charts.Series{
            .{ .name = messages.text("entry.ui.demo.income"), .values = &income, .color = theme.palette.positive },
            .{ .name = messages.text("entry.ui.demo.expense"), .values = &spending, .color = theme.palette.negative },
        };
        try charts.lines(ui, theme, .{ .name = "flow" }, &months, &series);
        try ui.close();
        try ui.close();
    }

    /// The date's calendar, when open; at the root, after everything else.
    pub fn calendar(self: *Finances, ui: *Ui, theme: *const themes.Theme) !void {
        _ = try pickers.calendar(ui, theme, .{ .name = "calendar" }, &self.date, &self.picker);
    }
};
