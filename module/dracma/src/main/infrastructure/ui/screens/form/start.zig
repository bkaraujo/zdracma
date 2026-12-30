//! Início: the money that came into and went out of the accounts of money (bank and cash) in the last months. Geral,
//! Entradas or Saídas; the figure of the period in large type, with what came in and went out; a pair of bars for
//! each month; and the period (this month, 3, 6 or 12 months). A card's purchase counts when its invoice is paid. The
//! eye hides the values.
const std = @import("std");

const overview = @import("application/usecases/overview_use_case.zig");
const Report = overview.Home;
const messages = @import("domain/shared/messages.zig");
const money = @import("domain/shared/money.zig");
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const reporteds = @import("infrastructure/ui/screens/form/reported.zig");
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const buttons = @import("infrastructure/ui/widgets/button.zig");
const charts = @import("infrastructure/ui/widgets/chart.zig");
const texts = @import("infrastructure/ui/widgets/text.zig");

/// The tab chosen: Geral, Entradas or Saídas, in the order of `kinds`.
pub const Kind = enum { all, incoming, outgoing };

/// The period chosen, in the order of `spans` and `lengths`.
pub const Span = enum { month, quarter, half, year };

/// The labels of the tabs, by the number of each `Kind`.
const kinds = [_][]const u8{ messages.text("start.all"), messages.text("start.incoming"), messages.text("start.outgoing") };
/// The labels of the periods, by the number of each `Span`.
const spans = [_][]const u8{
    messages.text("start.span.month"), messages.text("start.span.quarter"),
    messages.text("start.span.half"),  messages.text("start.span.year"),
};
/// How many months each `Span` has, by its number.
const lengths = [_]u16{ 1, 3, 6, 12 };
/// The months under the bars, short and in capitals, January first.
const upper = [_][]const u8{
    messages.text("start.month.1"),  messages.text("start.month.2"),  messages.text("start.month.3"),
    messages.text("start.month.4"),  messages.text("start.month.5"),  messages.text("start.month.6"),
    messages.text("start.month.7"),  messages.text("start.month.8"),  messages.text("start.month.9"),
    messages.text("start.month.10"), messages.text("start.month.11"), messages.text("start.month.12"),
};

/// Says under the figure what it counts: only money that moved, a card's purchase when its invoice is paid.
pub const note = messages.text("start.note");

/// The state of the screen: the tab, the period, whether the eye hides the values, and the report.
pub const Start = struct {
    kind: Kind = .all,
    span: Span = .half,
    hidden: bool = false,
    reported: reporteds.Reported,

    pub fn init(gpa: std.mem.Allocator) Start {
        return .{ .reported = .init(gpa) };
    }

    pub fn deinit(self: *Start) void {
        self.reported.deinit();
    }

    pub fn build(self: *Start, ui: *Ui, theme: *const themes.Theme, context: *Context) !void {
        const span = lengths[@backingInt(self.span)];
        const found = try self.reported.get(context, .{ .home = .{ .today = context.today, .span = span } });
        _ = try ui.open(.{ .name = "screen" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = ui.px(theme.space.large) });
        try self.head(ui, theme);
        switch (found) {
            .ready => |report| try self.summary(ui, theme, context, &report.home),
            else => try reporteds.placeholder(ui, theme, found),
        }
        try self.period(ui, theme);
        try ui.close();
    }

    /// Geral, Entradas, Saídas; and the eye.
    fn head(self: *Start, ui: *Ui, theme: *const themes.Theme) !void {
        _ = try ui.open(.{ .name = "head" }, .{ .axis = .row, .width = .{ .grow = 1 }, .gap = ui.px(theme.space.medium), .cross = .center });
        for (kinds, 0..) |text, index| {
            const kind: buttons.Kind = if (@backingInt(self.kind) == index) .primary else .secondary;
            if (try buttons.button(ui, theme, .{ .index = index }, text, .{ .kind = kind })) self.kind = @fromBackingInt(@intCast(index));
        }
        _ = try ui.leaf(.{ .name = "space" }, .{ .width = .{ .grow = 1 } });
        const eye = if (self.hidden) messages.text("start.values.show") else messages.text("start.values.hide");
        if (try buttons.button(ui, theme, .{ .name = "eye" }, eye, .{ .kind = .quiet })) self.hidden = !self.hidden;
        try ui.close();
    }

    /// The figure of the period, what came in and went out, and the bars.
    fn summary(self: *Start, ui: *Ui, theme: *const themes.Theme, context: *Context, found: *const Report) !void {
        const cards = @import("infrastructure/ui/widgets/card.zig");
        try cards.begin(ui, theme, .{ .name = "summary" }, .{ .height = .{ .grow = 1 } });
        const caption = try captionOf(context.scratch, self.kind, self.span);
        try texts.label(ui, theme, .{ .name = "caption" }, caption, .{ .kind = .muted, .width = .{ .grow = 1 } });
        const figure = try self.amount(context, figureOf(self.kind, found), self.kind == .all);
        try texts.label(ui, theme, .{ .name = "figure" }, figure, .{ .kind = .display, .width = .{ .grow = 1 } });
        try self.legend(ui, theme, context, found);
        try texts.label(ui, theme, .{ .name = "note" }, note, .{ .kind = .caption, .width = .{ .grow = 1 } });
        const labels = try context.scratch.alloc([]const u8, found.months.len);
        for (labels, found.months) |*label, month| label.* = upper[month.month.month - 1];
        const series = try seriesOf(context.scratch, theme, self.kind, found.months);
        try charts.grouped(ui, theme, .{ .name = "bars" }, labels, series, .{ .grow = true });
        try cards.end(ui);
    }

    /// Entradas and Saídas, each with its dot; only the one of the tab when it is not Geral.
    fn legend(self: *Start, ui: *Ui, theme: *const themes.Theme, context: *Context, total: *const Report) !void {
        const incoming: Dot = .{ .name = "incoming", .text = messages.text("start.incoming"), .value = total.incoming };
        const outgoing: Dot = .{ .name = "outgoing", .text = messages.text("start.outgoing"), .value = total.outgoing };
        _ = try ui.open(.{ .name = "legend" }, .{ .gap = ui.px(theme.space.small) });
        if (self.kind != .outgoing) try self.dot(ui, theme, context, incoming);
        if (self.kind != .incoming) try self.dot(ui, theme, context, outgoing);
        try ui.close();
    }

    /// A line of the legend: `name` is its key and picks its color, `text` is what it shows.
    const Dot = struct { name: []const u8, text: []const u8, value: money.Money };

    fn dot(self: *Start, ui: *Ui, theme: *const themes.Theme, context: *Context, which: Dot) !void {
        _ = try ui.open(.{ .name = which.name }, .{ .axis = .row, .gap = ui.px(theme.space.medium), .cross = .center });
        const side: uis.Size = .{ .fixed = ui.px(10) };
        _ = try ui.leaf(.{ .name = "dot" }, .{ .width = side, .height = side });
        const color = if (std.mem.eql(u8, which.name, "incoming")) theme.palette.positive else theme.palette.negative;
        try ui.paint(.{ .fill = .{ .color = color, .radius = 5 } });
        const text = try std.fmt.allocPrint(context.scratch, "{s} {s}", .{ which.text, try self.amount(context, which.value, false) });
        try texts.label(ui, theme, .{ .name = "text" }, text, .{ .kind = .muted });
        try ui.close();
    }

    /// Este mês, 3m, 6m, 1a.
    fn period(self: *Start, ui: *Ui, theme: *const themes.Theme) !void {
        _ = try ui.open(.{ .name = "period" }, .{ .axis = .row, .width = .{ .grow = 1 }, .gap = ui.px(theme.space.small) });
        try ui.paint(.{ .fill = .{ .color = theme.palette.surface, .radius = theme.radius +| 2 } });
        for (spans, 0..) |text, index| {
            const kind: buttons.Kind = if (@backingInt(self.span) == index) .primary else .quiet;
            const options: buttons.Options = .{ .kind = kind, .width = .{ .grow = 1 } };
            if (try buttons.button(ui, theme, .{ .index = index }, text, options)) self.span = @fromBackingInt(@intCast(index));
        }
        try ui.close();
    }

    /// "R$ 1.234,56", with its sign when `signed` ("+R$", "-R$"); dots when hidden.
    fn amount(self: *const Start, context: *Context, value: money.Money, signed: bool) ![]const u8 {
        const symbol = messages.text("format.currency.symbol");
        const sign = if (signed) signOf(value) else "";
        if (self.hidden) return std.fmt.allocPrint(context.scratch, "{s}{s} ••••••", .{ sign, symbol });

        const moneys = @import("infrastructure/ui/widgets/money.zig");
        var buffer: moneys.Buffer = undefined;
        return std.fmt.allocPrint(context.scratch, "{s}{s} {s}", .{ sign, symbol, moneys.format(&buffer, @intCast(@abs(value.cents))) });
    }
};

/// "Fluxo geral nos últimos 6 meses", "Entradas neste mês"…
pub fn captionOf(scratch: std.mem.Allocator, kind: Kind, span: Span) ![]const u8 {
    const what: []const u8 = switch (kind) {
        .all => messages.text("start.caption.all"),
        .incoming => messages.text("start.incoming"),
        .outgoing => messages.text("start.outgoing"),
    };
    const when: []const u8 = switch (span) {
        .month => messages.text("start.caption.month"),
        .quarter => messages.text("start.caption.quarter"),
        .half => messages.text("start.caption.half"),
        .year => messages.text("start.caption.year"),
    };
    return messages.fill(scratch, "start.caption", &.{
        .{ .name = "what", .value = .{ .text = what } },
        .{ .name = "when", .value = .{ .text = when } },
    });
}

/// "+" when it came in, "-" when it went out, nothing when zero.
pub fn signOf(value: money.Money) []const u8 {
    return if (value.cents > 0) "+" else if (value.cents < 0) "-" else "";
}

fn figureOf(kind: Kind, total: *const Report) money.Money {
    return switch (kind) {
        .all => total.net,
        .incoming => total.incoming,
        .outgoing => total.outgoing,
    };
}

fn seriesOf(scratch: std.mem.Allocator, theme: *const themes.Theme, kind: Kind, found: []const overview.Moved) ![]const charts.Series {
    const incoming = try scratch.alloc(i64, found.len);
    const outgoing = try scratch.alloc(i64, found.len);
    for (incoming, outgoing, found) |*in, *out, flow| {
        in.* = flow.incoming.cents;
        out.* = flow.outgoing.cents;
    }
    const both = try scratch.dupe(charts.Series, &.{
        .{ .name = messages.text("start.incoming"), .values = incoming, .color = theme.palette.positive },
        .{ .name = messages.text("start.outgoing"), .values = outgoing, .color = theme.palette.negative },
    });
    return switch (kind) {
        .all => both,
        .incoming => both[0..1],
        .outgoing => both[1..2],
    };
}
