// imports: 26
//! Extrato: the month of the accounts with a statement that are checked, at once. At the left, what the figures and
//! the table count (realized, both, planned) and the accounts, with a box each, by group (Banco, Cartão de crédito,
//! Corretora) and their balance. At the right, saldo inicial, entradas, saídas and saldo final, and the entries: the
//! day, the accounts checked it moves, the category's path with the bank's name under it, the value, and a pencil and
//! a trash can. The name, or a click on the row, opens the drawer of the entry; the pencil opens it editing; the trash
//! can asks before it deletes. Lançar, in the top bar, writes a new one. Where the facades give the transactions, the
//! screen reads and writes their copy (the database of `standalone`); else the book.
const std = @import("std");

const clock = @import("commons/clock.zig");

const module_name: []const u8 = "dracma.infrastructure.ui.screens.form";
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const mirrors = @import("infrastructure/ui/screens/facade/mirror.zig");
const unavailable = @import("infrastructure/ui/screens/unavailable.zig");
const entries = @import("infrastructure/ui/screens/dialog/entry_form.zig");
const removals = @import("infrastructure/ui/screens/dialog/entry_removal.zig");
const drawers = @import("infrastructure/ui/screens/dialog/statement_drawer.zig");
const kinds = @import("domain/ledger/kind.zig");
const statements = @import("domain/ledger/statement.zig");
const Line = statements.Line;
const date = @import("domain/shared/date.zig");
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const messages = @import("domain/shared/messages.zig");
const books = @import("infrastructure/ui/shell/book.zig");
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const badges = @import("infrastructure/ui/widgets/badge.zig");
const buttons = @import("infrastructure/ui/widgets/button.zig");
const cards = @import("infrastructure/ui/widgets/card.zig");
const icons = @import("infrastructure/ui/widgets/icon.zig");
const lists = @import("infrastructure/ui/widgets/list.zig");
const tables = @import("infrastructure/ui/widgets/table.zig");
const texts = @import("infrastructure/ui/widgets/text.zig");

const columns = [_]tables.Column{
    .{ .title = messages.text("entry.ui.date"), .width = .{ .fixed = 100 } },
    .{ .title = messages.text("statement.ui.column.account"), .width = .{ .fixed = 180 } },
    .{ .title = messages.text("entry.ui.description") },
    .{ .title = messages.text("entry.ui.value"), .width = .{ .fixed = 140 }, .alignment = .right },
    .{ .title = messages.text("statement.ui.column.actions"), .width = .{ .fixed = 80 }, .alignment = .right },
};

const shows = [_][]const u8{
    messages.text("statement.ui.show.realized"),
    messages.text("statement.ui.show.both"),
    messages.text("statement.ui.show.planned"),
};

/// The groups of the accounts at the left, as their titles show, and the types in each.
const groups = [_]struct { []const u8, []const kinds.Type }{
    .{ messages.text("statement.ui.heading.bank"), &.{ .bank, .cash } },
    .{ messages.text("statement.ui.heading.credit"), &.{.credit} },
    .{ messages.text("statement.ui.heading.broker"), &.{.broker} },
};

/// The left column, logical pixels.
const side = 220;

/// What the screen computes of the ledger: the accounts with a statement, those checked and their month. Each event (a
/// move of the pointer, a frame of the drawer coming in) draws a frame, and the month reads the whole ledger: they are
/// kept until what they depend on changes.
const Computed = struct {
    arena: std.heap.ArenaAllocator,
    key: ?Key = null,
    accounts: []const Id = &.{},
    scope: []const Id = &.{},
    month: ?statements.Statement = null,
};

/// What `Computed` depends on: the ledger read and its version (the book's, and the copy's), the month, what is counted
/// and the boxes checked.
const Key = struct { book: books.Stamp, copy: u64, period: date.YearMonth, show: usize, picks: u64 };

pub const Statement = struct {
    gpa: std.mem.Allocator,
    /// The accounts checked or unchecked by hand; the others are as their type says (banks checked).
    checked: std.AutoArrayHashMapUnmanaged(Id, bool) = .empty,
    /// Goes up with every box checked or unchecked.
    picks: u64 = 0,
    /// What is counted and shown: 0 realized, 1 both, 2 planned.
    show: usize = 1,
    scroll: lists.Scroll = .{},
    /// Of the list of the accounts at the left, which has a bar when they do not all fit.
    accounts_scroll: lists.Scroll = .{},
    drawer: drawers.Drawer,
    removal: removals.Removal = .{},
    entry: entries.Entry,
    computed: Computed,

    pub fn init(gpa: std.mem.Allocator) Statement {
        return .{ .gpa = gpa, .drawer = .init(gpa), .entry = .init(gpa), .computed = .{ .arena = .init(gpa) } };
    }

    pub fn deinit(self: *Statement) void {
        self.checked.deinit(self.gpa);
        self.drawer.deinit();
        self.entry.deinit();
        self.computed.arena.deinit();
    }

    /// When the drawer wants its next frame while it moves.
    pub fn wake(self: *const Statement, now: i64) ?i64 {
        return self.drawer.wake(now);
    }

    pub fn build(self: *Statement, ui: *Ui, theme: *const themes.Theme, outer: *Context) !void {
        const source = mirrored(outer);
        if (source) |found| found.sync(outer.scratch, true);
        var context = view(outer);
        if (source) |found| {
            if (context.shown == null) return unavailable.screen(ui, theme, found);
        }
        try self.screen(ui, theme, &context, source);
    }

    // parameters: 5
    fn screen(self: *Statement, ui: *Ui, theme: *const themes.Theme, context: *Context, source: ?*mirrors.Mirror) !void {
        var watch: clock.Stopwatch = .start();
        const computed = try self.compute(context);
        const ready = watch.lap();
        const scope = computed.scope;
        if (context.acted) try self.entry.create(context, if (scope.len > 0) scope[0] else null);
        const gap = ui.px(theme.space.large);
        _ = try ui.open(.{ .name = "screen" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = gap });
        if (source) |found| try unavailable.failure(ui, theme, found);
        if (computed.accounts.len == 0) return none(ui, theme);
        _ = try ui.open(.{ .name = "columns" }, .{ .axis = .row, .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = gap });
        _ = try ui.open(.{ .name = "side" }, .{ .width = .{ .fixed = ui.px(side) }, .height = .{ .grow = 1 }, .gap = gap });
        const tabs = @import("infrastructure/ui/widgets/tabs.zig");
        _ = try tabs.stack(ui, theme, .{ .name = "show" }, &shows, &self.show);
        try self.accountList(ui, theme, context, computed);
        try ui.close();
        const listed = watch.lap();
        _ = try ui.open(.{ .name = "main" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = gap });
        if (computed.month) |*found| {
            try self.figures(ui, theme, context, found);
            const summed = watch.lap();
            const shown = try self.visible(context, found);
            try self.table(ui, theme, context, .{ .statement = found, .lines = shown });
            try foot(ui, theme, context, shown.len);
            const times = .{ ready, listed, summed, shown.len };
            watch.verbose(module_name, "statement: computed in {d} us, accounts in {d} us, figures in {d} us, table of {d} lines", times);
        } else {
            try texts.label(ui, theme, .{ .name = "empty" }, messages.text("statement.ui.unchecked"), .{ .kind = .muted });
        }
        try ui.close();
        try ui.close();
        try ui.close();
    }

    /// What the screen shows of the ledger: as kept, or computed again when the ledger, the month, what is counted or
    /// the boxes changed.
    fn compute(self: *Statement, context: *const Context) !*const Computed {
        const key: Key = .{
            .book = context.book.stamp(),
            .copy = if (context.source) |copy| copy.version else 0,
            .period = context.period,
            .show = self.show,
            .picks = self.picks,
        };
        const kept = &self.computed;
        if (kept.key) |old| {
            if (std.meta.eql(old, key)) return kept;
        }
        kept.key = null;
        var watch: clock.Stopwatch = .start();
        _ = kept.arena.reset(.retain_capacity);
        var lasting = context.*;
        lasting.scratch = kept.arena.allocator();
        kept.accounts = try statementAccounts(&lasting);
        const listed = watch.lap();
        kept.scope = try self.scopeOf(&lasting, kept.accounts);
        kept.month = if (kept.scope.len > 0) try monthOf(&lasting, kept.scope) else null;
        kept.key = key;
        const shown = .{ kept.accounts.len, listed, kept.scope.len };
        watch.trace(module_name, "statement computed: {d} accounts listed in {d} us, {d} counted, the month", shown);
        return kept;
    }

    pub fn overlays(self: *Statement, ui: *Ui, theme: *const themes.Theme, outer: *Context) !void {
        var context = view(outer);
        if (mirrored(outer) != null and context.shown == null) return;
        _ = try self.entry.build(ui, theme, &context);
        try self.drawer.build(ui, theme, &context, &self.removal);
        if (try self.removal.build(ui, theme, &context)) {
            self.drawer.close();
            context.book.say(messages.text("entry.ui.removed"));
        }
    }

    /// Whether `id` is checked: as set by hand, else as its type says.
    pub fn isChecked(self: *const Statement, context: *const Context, id: Id) bool {
        if (self.checked.get(id)) |on| return on;
        return kinds.flags(context.chart().get(id).type).default_statement;
    }

    /// The accounts checked, in the tree's order.
    fn scopeOf(self: *const Statement, context: *const Context, accounts: []const Id) ![]const Id {
        var result: std.ArrayList(Id) = .empty;
        for (accounts) |id| {
            if (self.isChecked(context, id)) try result.append(context.scratch, id);
        }
        return result.items;
    }

    /// A row of the list of the accounts: the title of a group, or an account (its place in `accounts`).
    const Place = union(enum) { title: []const u8, account: usize };

    /// The accounts by group, each with its box, in a list that scrolls (with a bar) when they do not all fit.
    fn accountList(self: *Statement, ui: *Ui, theme: *const themes.Theme, context: *Context, computed: *const Computed) !void {
        const accounts = computed.accounts;
        try cards.begin(ui, theme, .{ .name = "accounts" }, .{ .height = .{ .grow = 1 } });
        var flat: std.ArrayList(Place) = .empty;
        for (groups) |group| {
            const first = flat.items.len;
            try flat.append(context.scratch, .{ .title = group[0] });
            for (accounts, 0..) |id, index| {
                const kind = context.chart().get(id).type;
                if (std.mem.indexOfScalar(kinds.Type, group[1], kind) != null) try flat.append(context.scratch, .{ .account = index });
            }
            if (flat.items.len == first + 1) _ = flat.pop();
        }
        const rows: lists.Rows = .{ .count = flat.items.len, .height = ui.px(theme.row) };
        const range = try lists.begin(ui, theme, .{ .name = "list" }, &self.accounts_scroll, rows, .{ .bar = true });
        for (flat.items[range.first..range.end], range.first..) |item, place| {
            switch (item) {
                .title => |text| try self.heading(ui, theme, place, text),
                .account => |index| try self.account(ui, theme, context, .{ .id = accounts[index], .index = place }),
            }
        }
        try lists.endBar(ui);
        try cards.end(ui);
    }

    /// An account with a statement, and its place in the list (its key).
    const Member = struct { id: Id, index: usize };

    fn heading(self: *Statement, ui: *Ui, theme: *const themes.Theme, place: usize, text: []const u8) !void {
        _ = self;
        _ = try ui.open(.{ .index = place }, .{ .axis = .row, .width = .{ .grow = 1 }, .height = .{ .fixed = ui.px(theme.row) }, .cross = .center });
        try texts.label(ui, theme, .{ .name = "title" }, text, .{ .kind = .tag });
        try ui.close();
    }

    fn account(self: *Statement, ui: *Ui, theme: *const themes.Theme, context: *Context, member: Member) !void {
        const id = member.id;
        const height: uis.Size = .{ .fixed = ui.px(theme.row) };
        const box: uis.Box = .{ .axis = .row, .width = .{ .grow = 1 }, .height = height, .cross = .center, .gap = ui.px(theme.space.small) };
        _ = try ui.open(.{ .index = member.index }, box);
        var on = self.isChecked(context, id);
        if (try buttons.checkbox(ui, theme, .{ .name = "box" }, &on, context.name(id))) {
            try self.checked.put(self.gpa, id, on);
            self.picks +%= 1;
        }
        try ui.close();
    }

    /// Saldo inicial, entradas, saídas and saldo final of what is counted.
    // parameters: 5
    fn figures(self: *const Statement, ui: *Ui, theme: *const themes.Theme, context: *const Context, found: *const statements.Statement) !void {
        const sums = found.figures(context.ledger(), showOf(self.show));
        const gap = ui.px(theme.space.large);
        _ = try ui.open(.{ .name = "figures" }, .{ .axis = .row, .width = .{ .grow = 1 }, .cross = .stretch, .gap = gap });
        const p = theme.palette;
        try cards.stat(ui, theme, .{ .name = "opening" }, .{
            .label = messages.text("statement.ui.opening"),
            .value = try context.amount(sums.opening),
        });
        const increases = try std.fmt.allocPrint(context.scratch, "+ {s}", .{try context.amount(sums.increases)});
        try cards.stat(ui, theme, .{ .name = "in" }, .{ .label = messages.text("statement.ui.increases"), .value = increases, .color = p.positive });
        const decreases = try std.fmt.allocPrint(context.scratch, "− {s}", .{try context.amount(sums.decreases.negated())});
        try cards.stat(ui, theme, .{ .name = "out" }, .{ .label = messages.text("statement.ui.decreases"), .value = decreases, .color = p.negative });
        const closing: cards.Stat = .{
            .label = messages.text("statement.ui.closing"),
            .value = try context.amount(sums.closing()),
            .highlight = true,
        };
        try cards.stat(ui, theme, .{ .name = "closing" }, closing);
        try ui.close();
    }

    /// The lines counted that have the search.
    fn visible(self: *const Statement, context: *const Context, found: *const statements.Statement) ![]const Line {
        var result: std.ArrayList(Line) = .empty;
        for (found.lines) |line| {
            if (!showOf(self.show).counts(line)) continue;
            if (!context.matches(line.tx.shown()) and !context.matches(line.tx.name orelse "")) continue;
            try result.append(context.scratch, line);
        }
        return result.items;
    }

    const Shown = struct { statement: *const statements.Statement, lines: []const Line };

    fn table(self: *Statement, ui: *Ui, theme: *const themes.Theme, context: *Context, it: Shown) !void {
        const height = ui.px(theme.row * 2 - 6);
        const range = try tables.tall(ui, theme, .{ .name = "entries" }, &columns, &self.scroll, .{ .count = it.lines.len, .height = height });
        for (it.lines[range.first..range.end], range.first..) |line, index| {
            const open = if (self.drawer.shown) |id| ids.eql(id, line.tx.id) else false;
            const state = try tables.rowOf(ui, theme, index, open, height);
            try self.row(ui, theme, context, .{ .statement = it.statement, .line = line });
            try tables.endRow(ui);
            if (state.clicked) try self.drawer.show(context, line.tx, false);
        }
        try tables.end(ui);
    }

    const Row = struct { statement: *const statements.Statement, line: Line };

    fn row(self: *Statement, ui: *Ui, theme: *const themes.Theme, context: *Context, it: Row) !void {
        const tx = it.line.tx;
        try tables.cell(ui, theme, &columns, 0, try contexts.day(context.scratch, tx.effective(it.line.legs[0])));
        try tables.cell(ui, theme, &columns, 1, try accountNames(context, it));
        try self.description(ui, theme, context, it);
        const value = it.statement.value(context.ledger(), it.line);
        const color = if (value.cents < 0) theme.palette.negative else theme.palette.positive;
        const sign = if (value.cents < 0) "− " else "+ ";
        const magnitude = if (value.cents < 0) value.negated() else value;
        const shown = try std.fmt.allocPrint(context.scratch, "{s}{s}", .{ sign, try context.amount(magnitude) });
        try tables.coloredCell(ui, theme, &columns, 3, shown, color);
        const box: uis.Box = .{ .axis = .row, .width = columns[4].size(ui), .justify = .end, .gap = ui.px(theme.space.small) };
        _ = try ui.open(.{ .index = 4 }, box);
        if (try icons.button(ui, theme, .{ .name = "edit" }, .edit)) try self.drawer.show(context, tx, true);
        if (try icons.button(ui, theme, .{ .name = "delete" }, .delete)) self.removal.ask(tx.id);
        try ui.close();
    }

    /// The category's path, with Planejado and the installment beside it, and the bank's name under it.
    fn description(self: *Statement, ui: *Ui, theme: *const themes.Theme, context: *Context, it: Row) !void {
        const tx = it.line.tx;
        _ = try ui.open(.{ .index = 2 }, .{ .width = columns[2].size(ui), .gap = ui.px(2) });
        _ = try ui.open(.{ .name = "top" }, .{ .axis = .row, .width = .{ .grow = 1 }, .cross = .center, .gap = ui.px(theme.space.small) });
        try texts.label(ui, theme, .{ .name = "path" }, try pathOf(context, it), .{ .kind = .strong });
        if (!it.line.realized()) try badges.badge(ui, theme, .{ .name = "planned" }, messages.text("statement.ui.show.planned"), .warning);
        if (tx.installed()) {
            const text = try std.fmt.allocPrint(context.scratch, "{d}/{d}", .{ it.line.legs[0].number(), tx.installments });
            try badges.badge(ui, theme, .{ .name = "installment" }, text, .neutral);
        }
        try ui.close();
        if (try buttons.link(ui, theme, .{ .name = "name" }, tx.name orelse tx.shown())) try self.drawer.show(context, tx, false);
        try ui.close();
    }
};

fn showOf(index: usize) statements.Show {
    return switch (index) {
        0 => .realized,
        2 => .planned,
        else => .both,
    };
}

/// The names of the accounts checked that the line moves.
fn accountNames(context: *const Context, it: Statement.Row) ![]const u8 {
    const touched = try it.statement.touched(context.ledger(), context.scratch, it.line);
    const names = try context.scratch.alloc([]const u8, touched.len);
    for (touched, names) |id, *name| name.* = context.name(id);
    return std.mem.join(context.scratch, ", ", names);
}

/// "Despesas › Moradia › Aluguel": from the root to the other side of the entry.
fn pathOf(context: *const Context, it: Statement.Row) ![]const u8 {
    const others = try it.statement.counterparts(context.ledger(), context.scratch, it.line);
    const chart = context.chart();
    var account = chart.get(if (others.len > 0) others[0] else it.statement.account);
    var names: std.ArrayList([]const u8) = .empty;
    try names.append(context.scratch, context.name(account.id));
    while (chart.parentOf(account)) |parent| : (account = parent) try names.insert(context.scratch, 0, context.name(parent.id));
    return std.mem.join(context.scratch, " › ", names.items);
}

/// "N lançamentos em dezembro".
fn foot(ui: *Ui, theme: *const themes.Theme, context: *const Context, count: usize) !void {
    const shells = @import("infrastructure/ui/shell/shell.zig");
    const args = [_]@import("commons/i18n.zig").Arg{
        .{ .name = "count", .value = .{ .plain = @intCast(count) } },
        .{ .name = "month", .value = .{ .text = shells.month_names[context.period.month - 1] } },
    };
    const text = if (count == 1)
        try messages.fill(context.scratch, "statement.ui.foot.one", &args)
    else
        try messages.fill(context.scratch, "statement.ui.foot.many", &args);
    try texts.label(ui, theme, .{ .name = "foot" }, text, .{ .kind = .muted });
}

/// The copy of the facades, when they give the transactions.
fn mirrored(outer: *const Context) ?*mirrors.Mirror {
    const source = outer.source orelse return null;
    return if (source.entries != null) source else null;
}

/// The context of this screen: through the copy of the facades, when they give the transactions.
fn view(outer: *const Context) Context {
    return if (mirrored(outer) != null) outer.through() else outer.*;
}

/// The accounts with a statement and in use, in the tree's order.
pub fn statementAccounts(context: *const Context) ![]const Id {
    const chart = context.chart();
    var result: std.ArrayList(Id) = .empty;
    for (try chart.ordered(context.scratch, try chart.rootIds(context.scratch))) |id| {
        const account = chart.get(id);
        if (kinds.flags(account.type).statement and !account.inactive) try result.append(context.scratch, id);
    }
    return result.items;
}

// coverage: off
/// The month of `scope`, accounts with a statement: the list offers no other, so the ledger doesn't refuse it.
fn monthOf(context: *const Context, scope: []const Id) !statements.Statement {
    return switch (try statements.scoped(context.ledger(), context.scratch, scope, context.period)) {
        .done => |found| found,
        .refused => error.NoStatement,
    };
}

fn none(ui: *Ui, theme: *const themes.Theme) !void {
    try cards.begin(ui, theme, .{ .name = "none" }, .{ .width = .fit });
    try texts.label(ui, theme, .{ .name = "title" }, messages.text("statement.ui.none"), .{ .kind = .title });
    const text = messages.text("statement.ui.none.hint");
    try texts.label(ui, theme, .{ .name = "text" }, text, .{ .kind = .muted });
    try cards.end(ui);
    try ui.close();
}
