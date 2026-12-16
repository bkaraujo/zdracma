// imports: 15
//! Início: the money that came into and went out of the accounts of money (bank and cash) in the last months. Geral,
//! Entradas or Saídas; the figure of the period in large type, with what came in and went out; a pair of bars for
//! each month; the period (this month, 3, 6 or 12 months); and the last entries that moved money, newest first. A
//! card's purchase counts when its invoice is paid. The eye hides the values.
const std = @import("std");
const money = @import("domain/money.zig");
const flows = @import("domain/report/cash_flow.zig");
const sums = @import("domain/report/sums.zig");
const uis = @import("ui/ui.zig");
const themes = @import("ui/theme.zig");
const texts = @import("ui/widgets/text.zig");
const buttons = @import("ui/widgets/button.zig");
const cards = @import("ui/widgets/card.zig");
const charts = @import("ui/widgets/chart.zig");
const lists = @import("ui/widgets/list.zig");
const contexts = @import("app/screens/context.zig");
const Context = contexts.Context;
const Ui = uis.Ui;
const Report = flows.CashFlow;

pub const Kind = enum { all, incoming, outgoing };

pub const Span = enum { month, quarter, half, year };

const kinds = [_][]const u8{ "Geral", "Entradas", "Saídas" };
const spans = [_][]const u8{ "Este mês", "3m", "6m", "1a" };
const lengths = [_]u16{ 1, 3, 6, 12 };
const upper = [_][]const u8{ "JAN", "FEV", "MAR", "ABR", "MAI", "JUN", "JUL", "AGO", "SET", "OUT", "NOV", "DEZ" };

pub const note = "Considera só o dinheiro que entrou e saiu das contas. Compras no cartão entram quando a fatura é paga.";

pub const Start = struct {
    kind: Kind = .all,
    span: Span = .half,
    hidden: bool = false,
    scroll: lists.Scroll = .{},

    pub fn build(self: *Start, ui: *Ui, theme: *const themes.Theme, context: *Context) !void {
        const date = @import("domain/date.zig");
        const spec: flows.Spec = .{ .last = date.monthOf(context.today), .span = lengths[@backingInt(self.span)] };
        const found = try flows.cashFlow(context.book.ledger(), context.scratch, spec);
        _ = try ui.open(.{ .name = "screen" }, .{ .axis = .row, .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = ui.px(theme.space.large) });
        _ = try ui.open(.{ .name = "flow" }, .{ .width = .{ .grow = 3 }, .height = .{ .grow = 1 }, .gap = ui.px(theme.space.large) });
        try self.head(ui, theme);
        try self.summary(ui, theme, context, &found);
        try self.period(ui, theme);
        try ui.close();
        try self.latest(ui, theme, context, &found);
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
        const eye = if (self.hidden) "Mostrar valores" else "Ocultar valores";
        if (try buttons.button(ui, theme, .{ .name = "eye" }, eye, .{ .kind = .quiet })) self.hidden = !self.hidden;
        try ui.close();
    }

    /// The figure of the period, what came in and went out, and the bars.
    fn summary(self: *Start, ui: *Ui, theme: *const themes.Theme, context: *Context, found: *const Report) !void {
        try cards.begin(ui, theme, .{ .name = "summary" }, .{});
        const caption = try captionOf(context.scratch, self.kind, self.span);
        try texts.label(ui, theme, .{ .name = "caption" }, caption, .{ .kind = .muted, .width = .{ .grow = 1 } });
        const figure = try self.amount(context, figureOf(self.kind, found.total), self.kind == .all);
        try texts.label(ui, theme, .{ .name = "figure" }, figure, .{ .kind = .display, .width = .{ .grow = 1 } });
        try self.legend(ui, theme, context, found.total);
        try texts.label(ui, theme, .{ .name = "note" }, note, .{ .kind = .caption, .width = .{ .grow = 1 } });
        const labels = try context.scratch.alloc([]const u8, found.months.len);
        for (labels, found.months) |*label, month| label.* = upper[month.month - 1];
        const series = try seriesOf(context.scratch, theme, self.kind, found.flows);
        try charts.grouped(ui, theme, .{ .name = "bars" }, labels, series, .{ .height = 220 });
        try cards.end(ui);
    }

    /// Entradas and Saídas, each with its dot; only the one of the tab when it is not Geral.
    fn legend(self: *Start, ui: *Ui, theme: *const themes.Theme, context: *Context, total: sums.Flow) !void {
        _ = try ui.open(.{ .name = "legend" }, .{ .gap = ui.px(theme.space.small) });
        if (self.kind != .outgoing) try self.dot(ui, theme, context, .{ .name = "incoming", .text = "Entradas", .value = total.incoming });
        if (self.kind != .incoming) try self.dot(ui, theme, context, .{ .name = "outgoing", .text = "Saídas", .value = total.outgoing });
        try ui.close();
    }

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

    /// The entries of the period that moved money, of the tab, newest first.
    fn latest(self: *Start, ui: *Ui, theme: *const themes.Theme, context: *Context, found: *const Report) !void {
        var lines: std.ArrayList(flows.Line) = .empty;
        for (found.lines) |line| {
            if (self.kind == .incoming and line.value.cents < 0) continue;
            if (self.kind == .outgoing and line.value.cents > 0) continue;
            try lines.append(context.scratch, line);
        }
        try cards.begin(ui, theme, .{ .name = "latest" }, .{ .width = .{ .grow = 2 }, .height = .{ .grow = 1 } });
        try texts.label(ui, theme, .{ .name = "title" }, "Últimos lançamentos", .{ .kind = .title });
        if (lines.items.len == 0) try texts.label(ui, theme, .{ .name = "none" }, "Nada entrou nem saiu no período.", .{ .kind = .muted });
        const rows: lists.Rows = .{ .count = lines.items.len, .height = ui.px(56) };
        const range = try lists.begin(ui, theme, .{ .name = "lines" }, &self.scroll, rows, .{});
        for (lines.items[range.first..range.end], range.first..) |line, index| try self.row(ui, theme, context, line, index);
        try lists.end(ui);
        try cards.end(ui);
    }

    // parameters: 6
    fn row(self: *Start, ui: *Ui, theme: *const themes.Theme, context: *Context, line: flows.Line, index: usize) !void {
        const height: uis.Size = .{ .fixed = ui.px(56) };
        const box: uis.Box = .{ .axis = .row, .width = .{ .grow = 1 }, .height = height, .gap = ui.px(theme.space.medium), .cross = .center };
        _ = try ui.open(.{ .index = index }, box);
        _ = try ui.open(.{ .name = "text" }, .{ .width = .{ .grow = 1 }, .gap = ui.px(2) });
        try texts.label(ui, theme, .{ .name = "name" }, line.transaction.shown(), .{ .kind = .strong, .width = .{ .grow = 1 } });
        try texts.label(ui, theme, .{ .name = "detail" }, try detailOf(context, line), .{ .kind = .caption, .width = .{ .grow = 1 } });
        try ui.close();
        const color = if (line.value.cents > 0) theme.palette.positive else theme.palette.negative;
        const value = try self.amount(context, line.value, true);
        try texts.label(ui, theme, .{ .name = "value" }, value, .{ .kind = .strong, .color = color });
        try ui.close();
    }

    /// "R$ 1.234,56", with its sign when `signed` ("+R$", "-R$"); dots when hidden.
    fn amount(self: *const Start, context: *Context, value: money.Money, signed: bool) ![]const u8 {
        const sign: []const u8 = if (!signed or value.cents == 0) "" else if (value.cents > 0) "+" else "-";
        if (self.hidden) return std.fmt.allocPrint(context.scratch, "{s}R$ ••••••", .{sign});

        const moneys = @import("ui/widgets/money.zig");
        var buffer: moneys.Buffer = undefined;
        return std.fmt.allocPrint(context.scratch, "{s}R$ {s}", .{ sign, moneys.format(&buffer, @intCast(@abs(value.cents))) });
    }
};

/// "Fluxo geral nos últimos 6 meses", "Entradas neste mês"…
pub fn captionOf(scratch: std.mem.Allocator, kind: Kind, span: Span) ![]const u8 {
    const what: []const u8 = switch (kind) {
        .all => "Fluxo geral",
        .incoming => "Entradas",
        .outgoing => "Saídas",
    };
    const when: []const u8 = switch (span) {
        .month => "neste mês",
        .quarter => "nos últimos 3 meses",
        .half => "nos últimos 6 meses",
        .year => "nos últimos 12 meses",
    };
    return std.fmt.allocPrint(scratch, "{s} {s}", .{ what, when });
}

fn figureOf(kind: Kind, total: sums.Flow) money.Money {
    return switch (kind) {
        .all => total.net(),
        .incoming => total.incoming,
        .outgoing => total.outgoing,
    };
}

fn seriesOf(scratch: std.mem.Allocator, theme: *const themes.Theme, kind: Kind, found: []const sums.Flow) ![]const charts.Series {
    const incoming = try scratch.alloc(i64, found.len);
    const outgoing = try scratch.alloc(i64, found.len);
    for (incoming, outgoing, found) |*in, *out, flow| {
        in.* = flow.incoming.cents;
        out.* = flow.outgoing.cents;
    }
    const both = try scratch.dupe(charts.Series, &.{
        .{ .name = "Entradas", .values = incoming, .color = theme.palette.positive },
        .{ .name = "Saídas", .values = outgoing, .color = theme.palette.negative },
    });
    return switch (kind) {
        .all => both,
        .incoming => both[0..1],
        .outgoing => both[1..2],
    };
}

/// "08 de dezembro • Supermercado • Nubank".
fn detailOf(context: *Context, line: flows.Line) ![]const u8 {
    const shells = @import("app/shell.zig");
    const day = try std.fmt.allocPrint(context.scratch, "{d:0>2} de {s}", .{ line.day.day, shells.month_names[line.day.month - 1] });
    return std.fmt.allocPrint(context.scratch, "{s} • {s} • {s}", .{ day, context.name(line.other), context.name(line.account) });
}
