//! Orçamento: what each income and expense account plans month by month in the year of the top bar, the groups adding
//! up their accounts, with the year's total and what was realized the year before; the result (income less expense)
//! at the foot. Previsto and realizado in cards. A month of an account without subaccounts is edited in its own cell,
//! as in a spreadsheet (`ui/widgets/cell.zig`): Enter, Tab and the arrows save it and go to the next one, Control+Enter
//! saves it for the months after it too, Escape gives up, a click elsewhere saves it.
const std = @import("std");

const planning = @import("application/usecases/planning_use_case.zig");
const Plan = planning.Budget;
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const messages = @import("domain/shared/messages.zig");

const Money = @FieldType(Plan, "total");
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const cell = @import("infrastructure/ui/widgets/cell.zig");
const grids = @import("infrastructure/ui/widgets/grid.zig");

/// The month of an account being edited, in the year it was opened in.
const Edit = struct { account: Id, year: u16, cell: cell.Editing };

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.ui.screens.form";

/// The screen between frames: the cell being edited (null for none), its report and its dialog.
pub const Budget = struct {
    scroll: grids.Scroll = .{},
    editing: ?Edit = null,
    /// Why a click or an edit set nothing.
    said: contexts.Note = .{},
    /// The plan of the year and what was realized.
    report: @import("infrastructure/ui/screens/form/reported.zig").Reported,
    /// Copiar realizado and Limpar ask first.
    write: @import("infrastructure/ui/screens/dialog/budget_write.zig").Write = .{},
    /// The groups closed in the table.
    folding: grids.Folding,

    pub fn init(gpa: std.mem.Allocator) Budget {
        return .{ .report = .init(gpa), .folding = .init(gpa) };
    }

    pub fn deinit(self: *Budget) void {
        self.report.deinit();
        self.folding.deinit();
    }

    pub fn build(self: *Budget, ui: *Ui, theme: *const themes.Theme, context: *Context) !void {
        const time = @import("commons/time.zig");
        var watch: time.clock.Stopwatch = .start();
        const told = context.book.said;
        if (context.tool) |tool| switch (tool) {
            .copy => self.write.confirming = .copy,
            .clear => self.write.confirming = .clear,
            else => {},
        };
        const found = try self.report.get(context, .{ .budget = .{ .year = context.period.year, .today = context.today } });
        const planned_in = watch.lap();
        _ = try ui.open(.{ .name = "screen" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = ui.px(theme.space.large) });
        const plan = switch (found) {
            .ready => |ready| &ready.budget,
            else => {
                const reporteds = @import("infrastructure/ui/screens/form/reported.zig");
                try reporteds.placeholder(ui, theme, found);
                return ui.close();
            },
        };
        try figures(ui, theme, context, plan);

        const dialogs = @import("infrastructure/ui/widgets/dialog.zig");
        try dialogs.said(ui, theme, self.said.shown(ui.input.edits));
        var shown: std.ArrayList(?Id) = .empty;
        var found_rows = try rowsOf(theme, context, plan, &shown);
        self.folding.fold(&found_rows, &shown, context.search.len > 0);
        const rows = found_rows.items;
        const listed = watch.lap();
        const before = try messages.fill(context.scratch, "budget.ui.column.before", &.{
            .{ .name = "year", .value = .{ .plain = context.period.year - 1 } },
        });
        var titles: [14][]const u8 = contexts.months ++ [_][]const u8{ messages.text("budget.ui.column.total"), "" };
        titles[13] = before;
        var toggled: ?usize = null;
        const head = messages.text("budget.ui.column.account");
        const edited = self.place(context, shown.items);
        const spec: grids.Spec = .{ .head = head, .titles = &titles, .edit = edited, .toggled = &toggled };
        const picked = try grids.grid(ui, theme, .{ .name = "grid" }, &self.scroll, spec, rows);
        const drawn = watch.lap();
        try self.settle(context, shown.items);
        // Salvar with nothing left to keep says so all the same.
        // One on its way says it when it is kept.
        if (context.tool == .save and self.said.len == 0 and context.book.said == told and !context.book.writing()) {
            context.book.say(messages.text("budget.ui.saved"));
        }
        if (picked) |at| if (self.editing == null) self.pick(context, shown.items, at);
        if (toggled) |row| try self.folding.flip(shown.items[row]);
        try ui.close();
        const timed = .{ planned_in, rows.len, listed, drawn };
        if (context.timed) watch.trace(module_name, "budget: plan in {d} us, {d} rows in {d} us, grid in {d} us, saved", timed);
    }

    pub fn overlays(self: *Budget, ui: *Ui, theme: *const themes.Theme, context: *Context) !void {
        if (try self.write.answered(context)) |refused| self.said.set(refused);
        const asked = try self.write.build(ui, theme, context) orelse return;
        const year = context.period.year;
        const computed: planning.PlanningUseCase = .{ .ledger = context.book.ledger() };
        const budgets = @import("domain/budget/budget.zig");
        const whole: budgets.Budget = switch (asked) {
            .copy => try computed.copied(context.scratch, year),
            .clear => .{ .year = year, .items = &.{} },
        };
        const actions = @import("infrastructure/ui/shell/actions.zig");
        if (try actions.saveBudget(context.book, context.scratch, whole)) |refused| {
            return self.said.set(try context.refusal(refused));
        }
        self.editing = null;
        self.said.len = 0;
        try self.write.sent(context, asked, year);
    }

    /// The cell being edited, on the row its account is shown on; none when the year changed or the search hid it.
    fn place(self: *Budget, context: *const Context, shown: []const ?Id) ?*cell.Editing {
        const edit = if (self.editing) |*edit| edit else return null;
        if (edit.year != context.period.year) return self.drop();
        for (shown, 0..) |account, row| {
            const id = account orelse continue;
            if (!ids.eql(id, edit.account)) continue;
            edit.cell.row = row;
            return &edit.cell;
        }
        return self.drop();
    }

    fn drop(self: *Budget) ?*cell.Editing {
        self.editing = null;
        return null;
    }

    /// What the person did with the cell: saved, it goes where the key said; refused, it stays open with the reason.
    fn settle(self: *Budget, context: *Context, shown: []const ?Id) !void {
        const edit = if (self.editing) |*edit| edit else return;
        switch (edit.cell.move) {
            .none => return,
            .cancel => {
                self.editing = null;
                self.said.len = 0;
                return;
            },
            else => {},
        }
        if (try save(context, edit)) |refused| {
            self.said.set(refused);
            edit.cell.reopen();
            return;
        }
        self.said.len = 0;
        self.editing = nextOf(context, shown, edit.*);
    }

    /// A month of an account without subaccounts opens in its cell.
    fn pick(self: *Budget, context: *const Context, shown: []const ?Id, at: grids.Pick) void {
        const account = shown[at.row] orelse return;
        if (at.column >= 12) return;
        if (context.chart().hasChildren(account)) {
            self.said.set(messages.text("budget.ui.group.refused"));
            return;
        }
        self.said.len = 0;
        self.editing = open(context, account, at.row, at.column);
    }
};

/// What `account` plans for the month of `column` in the year of the top bar, opened in its cell.
fn open(context: *const Context, account: Id, row: usize, column: usize) Edit {
    const year = context.period.year;
    const cents = plannedOf(context, account, year, @intCast(column + 1));
    return .{ .account = account, .year = year, .cell = .{ .row = row, .column = column, .cents = cents } };
}

fn plannedOf(context: *const Context, account: Id, year: u16, month: u8) i64 {
    for (context.book.ledger().budgets.get(year).items) |item| {
        if (item.month == month and ids.eql(item.account, account)) return item.amount.cents;
    }
    return 0;
}

/// Where the cell goes after it was saved: the next account without subaccounts up or down, the month beside it;
/// none past the edges, nor when it stays.
fn nextOf(context: *const Context, shown: []const ?Id, edit: Edit) ?Edit {
    const at = edit.cell;
    switch (at.move) {
        .up, .down => {
            const next = nextRow(context, shown, at.row, if (at.move == .up) -1 else 1) orelse return null;
            return open(context, next.account, next.row, at.column);
        },
        .left => return open(context, edit.account, at.row, std.math.sub(usize, at.column, 1) catch return null),
        .right => return if (at.column < 11) open(context, edit.account, at.row, at.column + 1) else null,
        else => return null,
    }
}

/// The next row, going `step`, of an account without subaccounts.
fn nextRow(context: *const Context, shown: []const ?Id, from: usize, step: isize) ?struct { row: usize, account: Id } {
    var row: isize = @intCast(from);
    while (true) {
        row += step;
        if (row < 0 or row >= shown.len) return null;
        const account = shown[@intCast(row)] orelse continue;
        if (!context.chart().hasChildren(account)) return .{ .row = @intCast(row), .account = account };
    }
}

/// Writes the year's budget with the figure of the cell in its month (and the months after it, with Control+Enter);
/// nothing when it is already so. The reason when refused.
fn save(context: *Context, edit: *const Edit) !?[]const u8 {
    const first: u8 = @intCast(edit.cell.column + 1);
    const last: u8 = if (edit.cell.move == .following) 12 else first;
    if (!changes(context, edit, first, last)) return null;

    const budgets = @import("domain/budget/budget.zig");
    var items: std.ArrayList(budgets.Item) = .empty;
    for (context.book.ledger().budgets.get(edit.year).items) |item| {
        const replaced = ids.eql(item.account, edit.account) and item.month >= first and item.month <= last;
        if (!replaced) try items.append(context.scratch, item);
    }
    if (edit.cell.cents != 0) {
        for (first..last + 1) |month| {
            try items.append(context.scratch, .{ .account = edit.account, .month = @intCast(month), .amount = .of(edit.cell.cents) });
        }
    }
    const budget: budgets.Budget = .{ .year = edit.year, .items = items.items };

    const actions = @import("infrastructure/ui/shell/actions.zig");
    const refused = try actions.saveBudget(context.book, context.scratch, budget) orelse return null;
    return try context.refusal(refused);
}

/// Whether a month from `first` to `last` plans other than the cell.
fn changes(context: *const Context, edit: *const Edit, first: u8, last: u8) bool {
    for (first..last + 1) |month| {
        if (plannedOf(context, edit.account, edit.year, @intCast(month)) != edit.cell.cents) return true;
    }
    return false;
}

fn figures(ui: *Ui, theme: *const themes.Theme, context: *Context, plan: *const Plan) !void {
    const p = theme.palette;
    _ = try ui.open(.{ .name = "figures" }, .{ .axis = .row, .width = .{ .grow = 1 }, .cross = .stretch, .gap = ui.px(theme.space.large) });

    const cards = @import("infrastructure/ui/widgets/card.zig");
    const income: cards.Stat = .{
        .label = messages.text("budget.ui.income.expected"),
        .value = try context.amount(plan.income),
        .color = p.positive,
    };
    try cards.stat(ui, theme, .{ .name = "income" }, income);
    const expense: cards.Stat = .{
        .label = messages.text("budget.ui.expense.expected"),
        .value = try context.amount(plan.expense),
        .color = p.negative,
    };
    try cards.stat(ui, theme, .{ .name = "expense" }, expense);
    const color = if (plan.total.cents < 0) p.negative else p.positive;
    try cards.stat(ui, theme, .{ .name = "result" }, .{
        .label = messages.text("budget.ui.result.expected"),
        .value = try context.amount(plan.total),
        .color = color,
    });
    const share = try contexts.share(context.scratch, plan.realized_share);
    const note = try messages.fill(context.scratch, "budget.ui.realized.share", &.{.{ .name = "share", .value = .{ .text = share } }});
    try cards.stat(ui, theme, .{ .name = "realized" }, .{
        .label = messages.text("budget.ui.expense.realized"),
        .value = try context.amount(plan.realized),
        .note = note,
    });
    try ui.close();
}

/// The rows of the accounts that have the search, and the result; `shown` gets the account of each (none for the result).
fn rowsOf(theme: *const themes.Theme, context: *Context, plan: *const Plan, shown: *std.ArrayList(?Id)) !std.ArrayList(grids.Row) {
    var rows: std.ArrayList(grids.Row) = .empty;

    for (plan.rows) |row| {
        if (!context.matches(row.name)) continue;
        const cells = try cellsOf(context, .{ .months = row.months, .total = row.total, .before = row.before }, null);
        try rows.append(context.scratch, .{ .name = row.name, .depth = row.depth, .strong = row.depth == 0, .cells = cells });
        try shown.append(context.scratch, row.id);
    }
    const color = if (plan.total.cents < 0) theme.palette.negative else theme.palette.positive;
    const cells = try cellsOf(context, .{ .months = plan.result, .total = plan.total, .before = plan.before }, color);
    try rows.append(context.scratch, .{ .name = messages.text("budget.ui.result"), .strong = true, .cells = cells });
    try shown.append(context.scratch, null);
    return rows;
}

/// The figures of a row of the grid.
const Figures = struct { months: [12]Money, total: Money, before: Money };

/// The months, the total and the year before, in `color` when given.
fn cellsOf(context: *Context, row: Figures, color: ?uis.Color) ![]const grids.Cell {
    const cells = try context.scratch.alloc(grids.Cell, 14);
    for (row.months, 0..) |value, index| cells[index] = .{ .text = try context.amount(value), .color = color };
    cells[12] = .{ .text = try context.amount(row.total), .color = color };
    cells[13] = .{ .text = try context.amount(row.before), .color = color };
    return cells;
}
