// imports: 15
//! Evolução: income and expense month by month in the year of the top bar, only the table: every account in a grid
//! (the months share the width and scroll sideways when they don't fit) with its total and average, an expense month
//! well above its average tinted as bad and well below as good. The average is of the months gone by since the first
//! with any movement, so a book started mid-year is not averaged with empty months. A click on a value marks it and
//! opens the panel of detail at the right: the path of its account from the root, what the value is (the month, the
//! total or the average, how many transactions and how much) and the transactions behind it, with a scroll bar always
//! in sight. The panel closes with Fechar.
const std = @import("std");

const overview = @import("application/usecases/overview_use_case.zig");
const Report = overview.Evolution;
const ids = @import("domain/shared.zig").id;
const messages = @import("domain/shared.zig").messages;
const money = @import("domain/shared.zig").money;
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const memories = @import("infrastructure/ui/screens/form/memory.zig");
const reporteds = @import("infrastructure/ui/screens/form/reported.zig");
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const grids = @import("infrastructure/ui/widgets/grid.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.ui.screens.form";

/// The titles of the columns after the account's: the twelve months, the total and the average.
const titles = contexts.months ++ [_][]const u8{ messages.text("widgets.column.total"), messages.text("widgets.column.average") };

/// The screen between frames: the table, its scroll and the panel of detail.
pub const Evolution = struct {
    /// Scrolled to the end at first: the last months, the total and the average.
    scroll: grids.Scroll = .{ .left = 1 << 30 },
    /// The value whose memory is open.
    memory: ?Asked = null,
    listed: memories.Listed,
    /// The report of the year, and the value whose memory is open.
    report: reporteds.Reported,
    value: reporteds.Reported,
    /// The groups closed in the table.
    folding: grids.Folding,

    pub fn init(gpa: std.mem.Allocator) Evolution {
        return .{ .listed = .init(gpa), .report = .init(gpa), .value = .init(gpa), .folding = .init(gpa) };
    }

    pub fn deinit(self: *Evolution) void {
        self.report.deinit();
        self.value.deinit();
        self.folding.deinit();
        self.listed.deinit();
    }

    pub fn build(self: *Evolution, ui: *Ui, theme: *const themes.Theme, context: *Context) !void {
        const time = @import("commons/time.zig");
        var watch: time.clock.Stopwatch = .start();
        const found = try self.report.get(context, .{ .evolution = .{
            .year = context.period.year,
            .today = context.today,
            .planned = context.planned,
        } });
        const reported = watch.lap();
        const gap = ui.px(theme.space.large);
        const screen = try ui.open(.{ .name = "screen" }, .{ .axis = .row, .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = gap });
        const report = switch (found) {
            .ready => |ready| &ready.evolution,
            else => {
                try reporteds.placeholder(ui, theme, found);
                return ui.close();
            },
        };
        var accounts: std.ArrayList(?ids.Id) = .empty;
        var found_rows = try rowsOf(theme, context, report, &accounts, self.memory);
        self.folding.fold(&found_rows, &accounts, context.search.len > 0);
        const rows = found_rows.items;
        const listed = watch.lap();
        var toggled: ?usize = null;
        const head = messages.text("widgets.column.account");
        const spec: grids.Spec = .{ .head = head, .titles = &titles, .toggled = &toggled };
        if (try grids.grid(ui, theme, .{ .name = "grid" }, &self.scroll, spec, rows)) |pick| {
            if (self.memory == null) self.keep(ui, screen.child("grid"), gap, spec.cell_width);
            self.memory = .{ .account = accounts.items[pick.row], .column = pick.column };
            self.listed.scroll = .{};
        }
        if (toggled) |row| try self.folding.flip(accounts.items[row]);
        const drawn = watch.lap();
        try self.detail(ui, theme, context, report);
        try ui.close();
        if (context.tool == .exporting) try exportTable(context, report);
        const shown = .{ reported, rows.len, listed, drawn };
        if (context.timed) watch.trace(module_name, "evolution: report in {d} us, {d} rows in {d} us, grid in {d} us, detail", shown);
    }

    // coverage: off
    /// The panel, `gap` pixels from it, takes its width off the grid's right: scrolls the least so the value just clicked (under the
    /// pointer, `cell` logical pixels wide at most) stays in sight. The grid was there, and so was the pointer.
    fn keep(self: *Evolution, ui: *const Ui, grid: uis.Id, gap: i32, cell: i32) void {
        const rect = ui.rectOf(grid) orelse return;
        const pointer = ui.input.pointer orelse return;
        const cut = memories.widthIn(ui, rect.w - gap) + gap;
        self.scroll.left +|= @max(pointer[0] + ui.px(cell) - (rect.x + rect.w - cut), 0);
    }

    /// The panel of the value asked, when one is.
    fn detail(self: *Evolution, ui: *Ui, theme: *const themes.Theme, context: *Context, report: *const Report) !void {
        const asked = self.memory orelse return;
        const row = rowOf(report, asked.account) orelse return;
        const found = try self.value.get(context, .{ .value = .{
            .year = context.period.year,
            .today = context.today,
            .account = asked.account,
            .column = @intCast(asked.column),
            .planned = context.planned,
        } });
        const value = switch (found) {
            .ready => |ready| &ready.value,
            else => {
                if (try memories.begin(ui, theme, .{ .name = "detail" }, row.name, true)) self.memory = null;
                try reporteds.placeholder(ui, theme, found);
                return memories.end(ui);
            },
        };
        if (try memories.begin(ui, theme, .{ .name = "detail" }, value.title, true)) self.memory = null;
        // The result has no transactions of its own: its caption counts none.
        const count: ?usize = if (asked.account == null) null else value.entries.len;
        const caption = try captionOf(context, asked.column, count, value.value);

        const texts = @import("infrastructure/ui/widgets/text.zig");
        try texts.label(ui, theme, .{ .name = "caption" }, caption, .{ .kind = .muted, .width = .{ .grow = 1 } });
        if (asked.account == null) {
            const none = messages.text("evolution.ui.none.result");
            try texts.label(ui, theme, .{ .name = "none" }, none, .{ .kind = .muted, .width = .{ .grow = 1 } });
        } else try memories.entries(ui, theme, context, value.entries, &self.listed);
        try memories.end(ui);
    }
};

/// A value of the grid: the account of its row and its column.
pub const Asked = struct { account: ?ids.Id, column: usize };

/// The row of `account` (none: the result); none when the report no longer lists it.
fn rowOf(report: *const Report, account: ?ids.Id) ?overview.Row {
    for (report.rows) |row| {
        if (sameAccount(row.id, account)) return row;
    }
    return null;
}

/// Whether both are the same account, or both the result.
fn sameAccount(a: ?ids.Id, b: ?ids.Id) bool {
    const left = a orelse return b == null;
    const right = b orelse return false;
    return ids.eql(left, right);
}

/// What the value is: "Ago/26 · 12 lançamentos · 5.999,10", "Total de 2026 · …" or "Média de 2026 · …".
pub fn captionOf(context: *const Context, column: usize, count: ?usize, value: money.Money) ![]const u8 {
    const i18n = @import("commons/i18n.zig");
    const scratch = context.scratch;
    const year = context.period.year;
    const years = [_]i18n.Arg{.{ .name = "year", .value = .{ .plain = year } }};
    const what = switch (column) {
        0...11 => try contexts.short(scratch, .{ .year = year, .month = @as(u8, @intCast(column + 1)) }),
        12 => try messages.fill(scratch, "evolution.ui.total", &years),
        else => try messages.fill(scratch, "evolution.ui.average", &years),
    };
    const found = count orelse return std.fmt.allocPrint(scratch, "{s} · {s}", .{ what, try context.amount(value) });
    const counts = [_]i18n.Arg{.{ .name = "count", .value = .{ .plain = @intCast(found) } }};
    const counted = if (found == 1)
        try messages.fill(scratch, "evolution.ui.count.one", &counts)
    else
        try messages.fill(scratch, "evolution.ui.count.many", &counts);
    return std.fmt.allocPrint(scratch, "{s} · {s} · {s}", .{ what, counted, try context.amount(value) });
}

/// The rows of the accounts that have the search, and the result; the account of each in `accounts` (none for the
/// result); the value `asked` marked as chosen.
fn rowsOf(
    theme: *const themes.Theme,
    context: *Context,
    report: *const Report,
    accounts: *std.ArrayList(?ids.Id),
    asked: ?Asked,
) !std.ArrayList(grids.Row) {
    var rows: std.ArrayList(grids.Row) = .empty;

    for (report.rows) |row| {
        if (row.id != null and !context.matches(row.name)) continue;
        try accounts.append(context.scratch, row.id);
        const cells = try cellsOf(theme, context, row, chosenOf(asked, row.id));
        try rows.append(context.scratch, .{ .name = row.name, .depth = row.depth, .strong = row.depth == 0, .cells = cells });
    }
    return rows;
}

/// The column of the value asked when it is in the row of `account`.
fn chosenOf(asked: ?Asked, account: ?ids.Id) ?usize {
    const value = asked orelse return null;
    return if (sameAccount(value.account, account)) value.column else null;
}

/// The table as a file: one line per row, the values with 2 places.
fn exportTable(context: *Context, report: *const Report) !void {
    const exports = @import("infrastructure/persistence/export_file.zig");
    const rows = try context.scratch.alloc([]const []const u8, report.rows.len + 1);
    const head = try context.scratch.alloc([]const u8, titles.len + 1);
    head[0] = messages.text("evolution.ui.column.group");
    @memcpy(head[1..], &titles);
    rows[0] = head;
    for (rows[1..], report.rows) |*line, row| {
        const fields = try context.scratch.alloc([]const u8, titles.len + 1);
        fields[0] = row.name;
        for (fields[1..], row.cells) |*field, cell| field.* = try context.amount(cell.value);
        line.* = fields;
    }
    const year = [_]@import("commons/i18n.zig").Arg{.{ .name = "year", .value = .{ .plain = context.period.year } }};
    const name = try messages.fill(context.scratch, "evolution.ui.file", &year);
    const folder = context.downloads orelse return context.warn(messages.text("shell.export.failed"));
    exports.save(context.scratch, folder, name, rows) catch return context.warn(messages.text("shell.export.failed"));
    context.book.say(messages.text("web.common.exported"));
}

/// The months, the total and the average; an expense month tinted as its heat says, the value `chosen` marked as chosen.
fn cellsOf(theme: *const themes.Theme, context: *Context, row: overview.Row, chosen: ?usize) ![]const grids.Cell {
    const cells = try context.scratch.alloc(grids.Cell, titles.len);
    for (cells, row.cells) |*cell, each| cell.* = .{ .text = try context.amount(each.value), .tint = tintOf(theme, each.heat) };
    if (chosen) |column| cells[column].tint = theme.palette.selection;
    return cells;
}

/// A month well above its average is bad, well below is good.
pub fn tintOf(theme: *const themes.Theme, heat: overview.Heat) ?uis.Color {
    return switch (heat) {
        .high => theme.palette.negative_tint,
        .low => theme.palette.positive_tint,
        .none => null,
    };
}
