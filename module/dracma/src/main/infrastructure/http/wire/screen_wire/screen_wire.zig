//! The functions of `wire/screen_wire`; the types name the ones that are their methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const planning = @import("application/budget.zig").planning;
const entries = @import("application/entries.zig");
const records = @import("application/records.zig");
const date = @import("commons/time.zig").date;
const statements = @import("domain/ledger.zig").statement;
const types = @import("infrastructure/http/wire/screen_wire/types.zig");
const ArchivedProject = types.ArchivedProject;
const Budget = types.Budget;
const BudgetRow = types.BudgetRow;
const CardTotal = types.CardTotal;
const Chart = types.Chart;
const ChartRow = types.ChartRow;
const Choice = types.Choice;
const Choices = types.Choices;
const Figures = types.Figures;
const FromError = types.FromError;
const Group = types.Group;
const GroupChoice = types.GroupChoice;
const Id = types.Id;
const Installments = types.Installments;
const Launch = types.Launch;
const Line = types.Line;
const Month = types.Month;
const MonthTotal = types.MonthTotal;
const Project = types.Project;
const ProjectCard = types.ProjectCard;
const ProjectGroup = types.ProjectGroup;
const ProjectItem = types.ProjectItem;
const Projects = types.Projects;
const Purchase = types.Purchase;
const Show = types.Show;
const Side = types.Side;
const Spend = types.Spend;
const Statement = types.Statement;
const StatementAccount = types.StatementAccount;
const Sums = types.Sums;

pub fn of(month: date.YearMonth) Month {
    return .{ .year = month.year, .month = month.month };
}

// To the wire.

pub fn projectsOf(scratch: Allocator, found: records.Projects) Allocator.Error!Projects {
    const groups = try scratch.alloc(ProjectGroup, found.groups.len);
    for (groups, found.groups) |*slot, group| {
        const cards = try scratch.alloc(ProjectCard, group.projects.len);
        for (cards, group.projects) |*card, each| card.* = .{ .id = each.id, .name = each.name, .progress = each.progress };
        slot.* = .{ .id = group.id, .name = group.name, .projects = cards };
    }
    const archived = try scratch.alloc(ArchivedProject, found.archived.len);
    for (archived, found.archived) |*slot, each| slot.* = .{ .id = each.id, .name = each.name, .group = each.group, .on = date.serial(each.on) };
    const choices = try scratch.alloc(GroupChoice, found.all_groups.len);
    for (choices, found.all_groups) |*slot, group| slot.* = .{ .id = group.id, .name = group.name };
    return .{ .groups = groups, .archived = archived, .choices = choices };
}

pub fn projectOf(scratch: Allocator, found: records.Project) Allocator.Error!Project {
    const spends = try scratch.alloc(Spend, found.spends.len);
    for (spends, found.spends) |*slot, each| slot.* = .{
        .name = each.name,
        .color = each.color,
        .expected = each.expected.cents,
        .used = each.used.cents,
        .progress = each.progress,
        .balance = each.expected.minus(each.used).cents,
    };
    const items = try scratch.alloc(ProjectItem, found.items.len);
    for (items, found.items) |*slot, each| slot.* = .{
        .id = each.id,
        .description = each.description,
        .category = each.category,
        .color = each.color,
        .expected = each.expected.cents,
        .used = each.used.cents,
        .entries = each.entries,
        .account = each.account,
    };
    return .{
        .id = found.id,
        .name = found.name,
        .group = found.group,
        .group_name = found.group_name,
        .archived = if (found.archived) |on| date.serial(on) else null,
        .expected = found.expected.cents,
        .used = found.used.cents,
        .progress = found.progress,
        .touched = found.touched,
        .spends = spends,
        .items = items,
        .balance = found.expected.minus(found.used).cents,
        .transactions = found.transactions,
    };
}

pub fn chartOf(scratch: Allocator, found: records.Chart) Allocator.Error!Chart {
    const rows = try scratch.alloc(ChartRow, found.rows.len);
    for (rows, found.rows) |*slot, row| slot.* = .{
        .id = row.id,
        .name = row.name,
        .depth = row.depth,
        .type = @enumFromInt(@intFromEnum(row.type)),
        .root = row.root,
        .inactive = row.inactive,
        .groups = row.groups,
        .balance = if (row.balance) |balance| balance.cents else null,
        .holds = row.holds,
        .color = row.color,
        .room = row.room,
    };
    return .{
        .day = date.serial(found.day),
        .rows = rows,
        .assets = sideOf(found.assets),
        .liabilities = sideOf(found.liabilities),
        .net = found.assets.total.plus(found.liabilities.total).cents,
    };
}

fn sideOf(side: records.Side) Side {
    return .{ .total = side.total.cents, .count = side.count, .inactive = side.inactive };
}

pub fn showOf(show: Show) statements.Show {
    return switch (show) {
        .both => .both,
        .realized => .realized,
        .planned => .planned,
    };
}

pub fn statementOf(scratch: Allocator, found: entries.Statement) Allocator.Error!Statement {
    const accounts = try scratch.alloc(StatementAccount, found.accounts.len);
    for (accounts, found.accounts) |*slot, account| {
        slot.* = .{ .id = account.id, .name = account.name, .group = groupOf(account.group), .checked = account.checked };
    }
    const lines = try scratch.alloc(Line, found.lines.len);
    for (lines, found.lines) |*slot, line| slot.* = .{
        .transaction = line.transaction,
        .day = date.serial(line.day),
        .accounts = line.accounts,
        .path = line.path,
        .name = line.name,
        .value = line.value.cents,
        .planned = line.planned,
        .number = line.number,
        .count = line.count,
        .gross = line.gross.cents,
        .original = line.original,
    };
    const figures: ?Figures = if (found.figures) |sums| .{
        .opening = sums.opening.cents,
        .increases = sums.increases.cents,
        .decreases = sums.decreases.cents,
        .closing = sums.closing().cents,
    } else null;
    return .{ .accounts = accounts, .figures = figures, .lines = lines };
}

fn groupOf(group: entries.Group) Group {
    return switch (group) {
        .bank => .bank,
        .credit => .credit,
        .broker => .broker,
    };
}

pub fn installmentsOf(scratch: Allocator, found: entries.Installments) Allocator.Error!Installments {
    const cards = try scratch.alloc(CardTotal, found.cards.len);
    for (cards, found.cards) |*slot, card| {
        slot.* = .{ .card = card.card, .total = card.total.cents, .count = card.count, .ending = card.ending, .due = date.serial(card.due) };
    }
    const months = try scratch.alloc(MonthTotal, found.months.len);
    for (months, found.months) |*slot, month| slot.* = .{ .year = month.month.year, .month = month.month.month, .total = month.total.cents };
    const purchases = try scratch.alloc(Purchase, found.purchases.len);
    for (purchases, found.purchases) |*slot, purchase| slot.* = .{
        .transaction = purchase.transaction,
        .name = purchase.name,
        .card = purchase.card,
        .number = purchase.number,
        .count = purchase.count,
        .value = purchase.value.cents,
        .remaining = purchase.remaining.cents,
        .progress = purchase.progress,
        .total = purchase.total.cents,
        .first = .of(purchase.first),
        .last = .of(purchase.last),
        .due = date.serial(purchase.due),
    };
    return .{
        .total = found.total.cents,
        .remaining = found.remaining.cents,
        .cards = cards,
        .months = months,
        .purchases = purchases,
        .count = found.count,
        .last = if (found.last) |last| .of(last) else null,
        .sums = .{ .value = found.sums.value.cents, .total = found.sums.total.cents, .remaining = found.sums.remaining.cents },
    };
}

pub fn choicesOf(scratch: Allocator, found: []const entries.Choice) Allocator.Error!Choices {
    const accounts = try scratch.alloc(Choice, found.len);
    for (accounts, found) |*slot, choice| {
        slot.* = .{ .id = choice.id, .name = choice.name, .depth = choice.depth, .pickable = choice.pickable };
    }
    return .{ .accounts = accounts };
}

pub fn budgetOf(scratch: Allocator, found: planning.Budget) Allocator.Error!Budget {
    const rows = try scratch.alloc(BudgetRow, found.rows.len);
    for (rows, found.rows) |*slot, row| slot.* = .{
        .id = row.id,
        .name = row.name,
        .depth = row.depth,
        .kind = @enumFromInt(@intFromEnum(row.kind)),
        .color = row.color,
        .months = try centsOf(scratch, &row.months),
        .total = row.total.cents,
        .before = row.before.cents,
    };
    return .{
        .year = found.year,
        .rows = rows,
        .result = try centsOf(scratch, &found.result),
        .total = found.total.cents,
        .before = found.before.cents,
        .income = found.income.cents,
        .income_average = found.income_average.cents,
        .expense = found.expense.cents,
        .expense_average = found.expense_average.cents,
        .percent = found.percent,
        .realized = found.realized.cents,
        .realized_share = found.realized_share,
    };
}

/// Orçamento as the client draws it; `error.Invalid` for what is not of the sizes a budget has.
pub fn budgetFrom(scratch: Allocator, sent: Budget) (Allocator.Error || error{Invalid})!planning.Budget {
    const rows = try scratch.alloc(planning.Row, sent.rows.len);
    for (rows, sent.rows) |*slot, row| slot.* = .{
        .id = row.id,
        .name = row.name,
        .depth = std.math.cast(u8, row.depth) orelse return error.Invalid,
        .kind = @enumFromInt(@intFromEnum(row.kind)),
        .color = row.color,
        .months = try monthsFrom(row.months),
        .total = .of(row.total),
        .before = .of(row.before),
    };
    return .{
        .year = std.math.cast(u16, sent.year) orelse return error.Invalid,
        .rows = rows,
        .result = try monthsFrom(sent.result),
        .total = .of(sent.total),
        .before = .of(sent.before),
        .income = .of(sent.income),
        .income_average = .of(sent.income_average),
        .expense = .of(sent.expense),
        .expense_average = .of(sent.expense_average),
        .percent = sent.percent,
        .realized = .of(sent.realized),
        .realized_share = sent.realized_share,
    };
}

fn monthsFrom(sent: []const i64) error{Invalid}![12]@import("domain/shared.zig").money.Money {
    var result: [12]@import("domain/shared.zig").money.Money = undefined;
    if (sent.len != result.len) return error.Invalid;
    for (&result, sent) |*slot, cents| slot.* = .of(cents);
    return result;
}

fn centsOf(scratch: Allocator, months: []const @import("domain/shared.zig").money.Money) Allocator.Error![]const i64 {
    const result = try scratch.alloc(i64, months.len);
    for (result, months) |*slot, month| slot.* = month.cents;
    return result;
}

// From the wire.

/// What Lançar asks, as the use case takes it; `error.Invalid` for a day that is no day or installments out of range.
pub fn launchFrom(launch: Launch, id: Id) error{Invalid}!entries.Launch {
    const ledger_wire = @import("infrastructure/http/wire/ledger_wire.zig");
    return .{
        .id = id,
        .income = launch.income,
        .description = launch.description,
        .note = launch.note,
        .cents = launch.cents,
        .day = try ledger_wire.day(launch.day),
        .installments = std.math.cast(u16, @max(launch.installments, 1)) orelse return error.Invalid,
        .realized = launch.realized,
        .account = launch.account,
        .category = launch.category,
    };
}

/// Extrato as the client draws it; `error.Invalid` for what is not of the sizes it has. Every one of these `From`
/// copies no text: it borrows from what was sent.
pub fn statementFrom(scratch: Allocator, sent: Statement) FromError!entries.Statement {
    const accounts = try scratch.alloc(entries.StatementAccount, sent.accounts.len);
    for (accounts, sent.accounts) |*slot, account| slot.* = .{
        .id = account.id,
        .name = account.name,
        .group = @enumFromInt(@intFromEnum(account.group)),
        .checked = account.checked,
    };
    const lines = try scratch.alloc(entries.Line, sent.lines.len);
    for (lines, sent.lines) |*slot, line| slot.* = .{
        .transaction = line.transaction,
        .day = try dayFrom(line.day),
        .accounts = line.accounts,
        .path = line.path,
        .name = line.name,
        .value = .of(line.value),
        .gross = .of(line.gross),
        .planned = line.planned,
        .number = try narrow(u16, line.number),
        .count = try narrow(u16, line.count),
        .original = line.original,
    };
    const figures: ?statements.Figures = if (sent.figures) |sums| .{
        .opening = .of(sums.opening),
        .increases = .of(sums.increases),
        .decreases = .of(sums.decreases),
    } else null;
    return .{ .accounts = accounts, .figures = figures, .lines = lines };
}

pub fn installmentsFrom(scratch: Allocator, sent: Installments) FromError!entries.Installments {
    const cards = try scratch.alloc(entries.CardTotal, sent.cards.len);
    for (cards, sent.cards) |*slot, card| slot.* = .{
        .card = card.card,
        .total = .of(card.total),
        .count = try narrow(u16, card.count),
        .ending = try narrow(u16, card.ending),
        .due = try dayFrom(card.due),
    };
    var months: [entries.ahead]entries.MonthTotal = undefined;
    if (sent.months.len != months.len) return error.Invalid;
    for (&months, sent.months) |*slot, month| slot.* = .{ .month = try monthFrom(month.year, month.month), .total = .of(month.total) };
    const purchases = try scratch.alloc(entries.Purchase, sent.purchases.len);
    for (purchases, sent.purchases) |*slot, purchase| slot.* = .{
        .transaction = purchase.transaction,
        .name = purchase.name,
        .card = purchase.card,
        .number = try narrow(u16, purchase.number),
        .count = try narrow(u16, purchase.count),
        .progress = purchase.progress,
        .value = .of(purchase.value),
        .total = .of(purchase.total),
        .remaining = .of(purchase.remaining),
        .first = try givenMonth(purchase.first orelse return error.Invalid),
        .last = try givenMonth(purchase.last orelse return error.Invalid),
        .due = try dayFrom(purchase.due),
    };
    const sums = sent.sums orelse Sums{};
    return .{
        .total = .of(sent.total),
        .remaining = .of(sent.remaining),
        .count = try narrow(u16, sent.count),
        .last = if (sent.last) |last| try givenMonth(last) else null,
        .cards = cards,
        .months = months,
        .purchases = purchases,
        .sums = .{ .value = .of(sums.value), .total = .of(sums.total), .remaining = .of(sums.remaining) },
    };
}

pub fn chartFrom(scratch: Allocator, sent: Chart) FromError!records.Chart {
    const kinds = @import("domain/ledger.zig").kind;
    const rows = try scratch.alloc(records.Row, sent.rows.len);
    for (rows, sent.rows) |*slot, row| slot.* = .{
        .id = row.id,
        .name = row.name,
        .depth = try narrow(u8, row.depth),
        .type = @as(kinds.Type, @enumFromInt(@intFromEnum(row.type))),
        .root = row.root,
        .inactive = row.inactive,
        .groups = row.groups,
        .balance = if (row.balance) |balance| .of(balance) else null,
        .holds = row.holds,
        .color = row.color,
        .room = row.room,
    };
    return .{ .day = try dayFrom(sent.day), .rows = rows, .assets = sideFrom(sent.assets), .liabilities = sideFrom(sent.liabilities) };
}

fn sideFrom(sent: ?Side) records.Side {
    const side = sent orelse return .{};
    return .{ .total = .of(side.total), .count = side.count, .inactive = side.inactive };
}

pub fn projectsFrom(scratch: Allocator, sent: Projects) FromError!records.Projects {
    const stores = @import("domain/ledger.zig").projects;
    const groups = try scratch.alloc(records.ProjectGroup, sent.groups.len);
    for (groups, sent.groups) |*slot, group| {
        const cards = try scratch.alloc(records.ProjectCard, group.projects.len);
        for (cards, group.projects) |*card, each| card.* = .{ .id = each.id, .name = each.name, .progress = each.progress };
        slot.* = .{ .id = group.id, .name = group.name, .projects = cards };
    }
    const archived = try scratch.alloc(records.ArchivedProject, sent.archived.len);
    for (archived, sent.archived) |*slot, each| {
        slot.* = .{ .id = each.id, .name = each.name, .group = each.group, .on = try dayFrom(each.on) };
    }
    const choices = try scratch.alloc(stores.Group, sent.choices.len);
    for (choices, sent.choices) |*slot, choice| slot.* = .{ .id = choice.id, .name = choice.name };
    return .{ .groups = groups, .archived = archived, .all_groups = choices };
}

pub fn projectFrom(scratch: Allocator, sent: Project) FromError!records.Project {
    const spends = try scratch.alloc(records.Spend, sent.spends.len);
    for (spends, sent.spends) |*slot, each| slot.* = .{
        .name = each.name,
        .color = each.color,
        .expected = .of(each.expected),
        .used = .of(each.used),
        .progress = each.progress,
    };
    const items = try scratch.alloc(records.Item, sent.items.len);
    for (items, sent.items) |*slot, each| slot.* = .{
        .id = each.id,
        .account = each.account,
        .description = each.description,
        .category = each.category,
        .color = each.color,
        .expected = .of(each.expected),
        .used = .of(each.used),
        .entries = each.entries,
    };
    return .{
        .id = sent.id,
        .name = sent.name,
        .group = sent.group,
        .group_name = sent.group_name,
        .archived = if (sent.archived) |on| try dayFrom(on) else null,
        .expected = .of(sent.expected),
        .used = .of(sent.used),
        .progress = sent.progress,
        .touched = sent.touched,
        .transactions = sent.transactions,
        .spends = spends,
        .items = items,
    };
}

fn narrow(comptime T: type, value: u32) error{Invalid}!T {
    return std.math.cast(T, value) orelse error.Invalid;
}

fn dayFrom(value: i32) error{Invalid}!date.Date {
    return date.ofSerial(value) orelse error.Invalid;
}

fn monthFrom(year: u32, month: u32) error{Invalid}!date.YearMonth {
    if (month < 1 or month > 12) return error.Invalid;
    return .{ .year = try narrow(u16, year), .month = @intCast(month) };
}

fn givenMonth(sent: Month) error{Invalid}!date.YearMonth {
    return monthFrom(sent.year, sent.month);
}
