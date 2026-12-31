// imports: 11
//! Use cases of the screens of the records (Plano de contas, and next Projetos and Orçamento) as the server computes
//! them: what each screen shows of the ledger comes ready, so that a client only draws it. The results live in
//! `scratch` and borrow from the ledger: valid until it changes.
const std = @import("std");
const Allocator = std.mem.Allocator;

const entries = @import("application/usecases/entries_use_case.zig");
const texts = @import("commons/text.zig");
const kinds = @import("domain/ledger/kind.zig");
const ledgers = @import("domain/ledger/ledger.zig");
const Ledger = ledgers.Ledger;
const reports = @import("domain/projects/report.zig");
const stores = @import("domain/projects/store.zig");
const Money = @import("domain/shared.zig").money.Money;
const date = @import("domain/shared.zig").date;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const messages = @import("domain/shared.zig").messages;

/// A row of Plano de contas: under its groups by `depth`, its type, its balance at the end of the day when it has a
/// statement, and the types of the accounts it can hold (a bit for each `kinds.Type`, none for an account of money).
pub const Row = struct {
    id: Id,
    name: []const u8,
    depth: u8,
    type: kinds.Type,
    root: bool,
    inactive: bool,
    groups: bool,
    balance: ?Money,
    holds: u32,
    /// Whether an account under it would still be within the levels a chart may have.
    room: bool,
    /// 1 and up for the groups right under Despesas, which the screens tell apart by color; 0 for the others.
    color: u32,
};

/// The accounts of money under Ativo or Passivo: what they add up to, how many, and how many are inactive.
pub const Side = struct { total: Money = .zero, count: u32 = 0, inactive: u32 = 0 };

/// Plano de contas at the end of a day.
pub const Chart = struct {
    /// The day of the balances.
    day: date.Date,
    /// In the tree's order: the ones that have the search, and their groups.
    rows: []const Row,
    assets: Side,
    liabilities: Side,
};

/// A project in the list: how far it went, hundredths of a percent of what it expects (more than 10000 past it).
pub const ProjectCard = struct { id: Id, name: []const u8, progress: u32 };

/// A group of projects, by name; the projects of no group come last, under a group with no id.
pub const ProjectGroup = struct { id: ?Id, name: []const u8, projects: []const ProjectCard };

/// A project archived `on` that day; `group` is the name of its group.
pub const ArchivedProject = struct { id: Id, name: []const u8, group: []const u8, on: date.Date };

/// The list of Projetos: the open ones by group, and the archived apart.
pub const Projects = struct {
    groups: []const ProjectGroup,
    archived: []const ArchivedProject,
    /// Every group, for the lists that pick one, by name.
    all_groups: []const stores.Group,
};

/// What a project spent under a group of Despesas, and what it expected there.
pub const Spend = struct {
    name: []const u8,
    color: u32,
    expected: Money,
    used: Money,
    progress: u32,

    pub fn balance(self: Spend) Money {
        return self.expected.minus(self.used);
    }
};

/// An item with its account and what was used of it.
pub const Item = struct {
    id: Id,
    account: Id,
    description: []const u8,
    category: []const u8,
    color: u32,
    expected: Money,
    used: Money,
    entries: u32,

    pub fn balance(self: Item) Money {
        return self.expected.minus(self.used);
    }
};

/// A project: its figures, what it spent by group of Despesas and its items.
pub const Project = struct {
    id: Id,
    name: []const u8,
    group: ?Id,
    group_name: []const u8,
    archived: ?date.Date,
    expected: Money,
    used: Money,
    progress: u32,
    /// Its items with transactions.
    touched: u32,
    /// The transactions on its items, each once.
    transactions: u32,
    spends: []const Spend,
    items: []const Item,

    pub fn balance(self: Project) Money {
        return self.expected.minus(self.used);
    }
};

/// Reads `ledger` and changes nothing.
pub const RecordsUseCase = struct {
    ledger: *const Ledger,

    /// Plano de contas: the tree, the balances of the accounts of money at the end of `day`, and their sums.
    pub fn chart(self: RecordsUseCase, scratch: Allocator, day: date.Date, search: []const u8) Allocator.Error!Chart {
        const tree = &self.ledger.chart;
        const all = try tree.ordered(scratch, try tree.rootIds(scratch));
        const shown = try self.shownOf(scratch, all, search);
        var result: Chart = .{ .day = day, .rows = &.{}, .assets = .{}, .liabilities = .{} };
        var rows: std.ArrayList(Row) = .empty;
        var colors: u32 = 0;
        const after = date.fromSerial(date.serial(day) + 1);
        for (all) |id| {
            const account = tree.get(id);
            const balance = try self.balanceOf(scratch, account, after);
            if (balance) |found| {
                const side = if (tree.rootOf(account).type == .asset) &result.assets else &result.liabilities;
                side.* = .{ .total = side.total.plus(found), .count = side.count + 1, .inactive = side.inactive + @intFromBool(account.inactive) };
            }
            const colored = colorful(tree, account);
            colors += @intFromBool(colored);
            if (!shown.contains(id)) continue;
            try rows.append(scratch, .{
                .id = id,
                .name = self.names().name(id),
                .depth = depthOf(tree, account),
                .type = account.type,
                .root = account.parent == null,
                .inactive = account.inactive,
                .groups = tree.hasChildren(id),
                .balance = balance,
                .holds = holdsOf(tree, account),
                .room = roomUnder(tree, account),
                .color = if (colored) colors else 0,
            });
        }
        result.rows = rows.items;
        return result;
    }

    /// Projetos: the projects not archived by group, the archived ones, those whose name has the search.
    pub fn projects(self: RecordsUseCase, scratch: Allocator, search: []const u8) Allocator.Error!Projects {
        const store = &self.ledger.projects;
        const wanted = try texts.normalize(scratch, search);

        const project_rules = @import("domain/projects/project.zig");
        const groups = try project_rules.sorted(scratch, stores.Group, store.groups.values());
        const listed = try project_rules.sorted(scratch, stores.Project, store.projects.values());
        var result: std.ArrayList(ProjectGroup) = .empty;
        var archived: std.ArrayList(ArchivedProject) = .empty;
        for (groups) |group| try result.append(scratch, .{ .id = group.id, .name = group.name, .projects = &.{} });
        try result.append(scratch, .{ .id = null, .name = messages.text("report.project.no_group"), .projects = &.{} });
        const cards = try scratch.alloc(std.ArrayList(ProjectCard), result.items.len);
        for (cards) |*each| each.* = .empty;
        for (listed) |listed_project| {
            if (std.mem.indexOf(u8, try texts.normalize(scratch, listed_project.name), wanted) == null) continue;
            const at = groupIndex(groups, listed_project.group);
            if (store.archived.get(listed_project.id)) |on| {
                const group_name = if (at < groups.len) groups[at].name else messages.text("report.project.no_group");
                try archived.append(scratch, .{ .id = listed_project.id, .name = listed_project.name, .group = group_name, .on = on });
                continue;
            }
            const report = try reports.report(self.ledger, scratch, listed_project.id);
            const progress = progressOf(usedOf(report.lines), report.expected);
            try cards[at].append(scratch, .{ .id = listed_project.id, .name = listed_project.name, .progress = progress });
        }
        var kept: std.ArrayList(ProjectGroup) = .empty;
        for (result.items, cards) |group, found| {
            if (found.items.len > 0) try kept.append(scratch, .{ .id = group.id, .name = group.name, .projects = found.items });
        }
        return .{ .groups = kept.items, .archived = archived.items, .all_groups = groups };
    }

    /// One project: none when there is no such project.
    pub fn project(self: RecordsUseCase, scratch: Allocator, id: Id) Allocator.Error!?Project {
        const store = &self.ledger.projects;
        const found = store.projects.get(id) orelse return null;
        const report = try reports.report(self.ledger, scratch, id);
        const spends = try scratch.alloc(Spend, report.groups.len);
        for (spends, report.groups) |*slot, group| slot.* = .{
            .name = self.names().name(group.account),
            .color = try self.colorOf(scratch, group.account),
            .expected = group.expected,
            .used = group.spent,
            .progress = progressOf(group.spent, group.expected),
        };
        const listed = try scratch.alloc(Item, report.lines.len);
        var touched: u32 = 0;
        for (listed, report.lines) |*slot, line| {
            touched += @intFromBool(line.entries > 0);
            slot.* = .{
                .id = line.item.id,
                .account = line.item.account,
                .description = line.item.description,
                .category = try self.categoryOf(scratch, line.item.account),
                .color = try self.colorOf(scratch, line.item.account),
                .expected = line.item.expected,
                .used = line.used,
                .entries = line.entries,
            };
        }
        const used = usedOf(report.lines);
        const group = if (found.group) |given| store.groups.get(given) else null;
        return .{
            .id = id,
            .name = found.name,
            .group = found.group,
            .group_name = if (group) |known| known.name else messages.text("report.project.no_group"),
            .archived = store.archived.get(id),
            .expected = report.expected,
            .used = used,
            .progress = progressOf(used, report.expected),
            .touched = touched,
            .transactions = report.transactions,
            .spends = spends,
            .items = listed,
        };
    }

    /// "Moradia · Manutenção": the account under its groups, without the root.
    fn categoryOf(self: RecordsUseCase, scratch: Allocator, id: Id) Allocator.Error![]const u8 {
        const tree = &self.ledger.chart;
        var account = tree.get(id);
        var parts: std.ArrayList([]const u8) = .empty;
        while (tree.parentOf(account)) |parent| : (account = parent) try parts.insert(scratch, 0, account.name);
        return std.mem.join(scratch, " · ", parts.items);
    }

    /// The color of the group of Despesas the account is in, as Plano de contas numbers them; 0 for none.
    pub fn colorOf(self: RecordsUseCase, scratch: Allocator, id: Id) Allocator.Error!u32 {
        const tree = &self.ledger.chart;
        var account = tree.get(id);
        while (!colorful(tree, account)) account = tree.parentOf(account) orelse return 0;
        var index: u32 = 0;
        for (try tree.children(scratch, tree.rootOf(account).id)) |each| {
            index += @intFromBool(colorful(tree, tree.get(each)));
            if (ids.eql(each, account.id)) break;
        }
        return index;
    }

    fn names(self: RecordsUseCase) entries.EntriesUseCase {
        return .{ .ledger = self.ledger };
    }

    /// The accounts whose name has the search, and their groups; all of them without it.
    pub fn shownOf(self: RecordsUseCase, scratch: Allocator, all: []const Id, search: []const u8) Allocator.Error!std.AutoHashMapUnmanaged(Id, void) {
        const tree = &self.ledger.chart;
        const wanted = try texts.normalize(scratch, search);
        var shown: std.AutoHashMapUnmanaged(Id, void) = .empty;
        for (all) |id| {
            var account = tree.get(id);
            if (wanted.len > 0 and std.mem.indexOf(u8, try texts.normalize(scratch, self.names().name(id)), wanted) == null) continue;
            try shown.put(scratch, id, {});
            while (tree.parentOf(account)) |parent| : (account = parent) try shown.put(scratch, parent.id, {});
        }
        return shown;
    }

    /// For an account of money, what the legs of it and its subaccounts realized before `day`; none for the others.
    fn balanceOf(self: RecordsUseCase, scratch: Allocator, account: anytype, day: date.Date) Allocator.Error!?Money {
        if (kinds.flags(account.type).nature != .finance) return null;

        const periods = @import("domain/ledger/period.zig");
        const members = try periods.membersOf(scratch, &self.ledger.chart, &.{account.id});
        return periods.openingOf(self.ledger, &members, day).realized;
    }
};

/// What Plano de contas at the end of `day` reads of the ledger: the balances as the month of the day after begins, and
/// the transactions of that month up to `day` (none when it is the last of its month).
pub fn chartPart(day: date.Date) @import("application/ports/shared_ledger.zig").Part {
    const month = date.monthOf(date.fromSerial(date.serial(day) + 1));
    return .{ .totals = .{ .first = month, .last = month }, .listed = .{ .days = .{ .first = date.first(month), .last = day } } };
}

/// What Projetos reads of the ledger, all of them or one: the projects and the transactions on their items. Not the
/// totals, which are of the accounts and tell no item.
pub fn projectsPart(project: ?Id) @import("application/ports/shared_ledger.zig").Part {
    return .{ .projects = true, .listed = .{ .items = project } };
}

fn usedOf(lines: []const reports.Line) Money {
    var total: Money = .zero;
    for (lines) |line| total = total.plus(line.used);
    return total;
}

/// `used` of `expected` in hundredths of a percent; 0 when nothing is expected or used.
fn progressOf(used: Money, expected: Money) u32 {
    return @intCast(std.math.clamp(used.shareOf(expected), 0, std.math.maxInt(u32)));
}

/// Where the group of `group` is among `groups`; past them for none.
fn groupIndex(groups: []const stores.Group, group: ?Id) usize {
    const wanted = group orelse return groups.len;
    for (groups, 0..) |each, index| {
        if (ids.eql(each.id, wanted)) return index;
    }
    return groups.len;
}

/// A group right under Despesas, which the screens tell apart by color.
fn colorful(tree: anytype, account: anytype) bool {
    const parent = tree.parentOf(account) orelse return false;
    return parent.parent == null and account.type == .expense and tree.hasChildren(account.id);
}

fn depthOf(tree: anytype, account: anytype) u8 {
    var depth: u8 = 0;
    var each = account;
    while (tree.parentOf(each)) |parent| : (depth +|= 1) each = parent;
    return depth;
}

fn roomUnder(tree: anytype, account: anytype) bool {
    const chart_edit = @import("domain/ledger/chart_edit.zig");
    return chart_edit.hasRoom(tree, account);
}

/// A bit for each type of account `account` can hold.
fn holdsOf(tree: anytype, account: anytype) u32 {
    var result: u32 = 0;

    const chart_edit = @import("domain/ledger/chart_edit.zig");
    for (std.enums.values(kinds.Type)) |t| {
        if (chart_edit.accepts(tree, account, t)) result |= @as(u32, 1) << @intFromEnum(t);
    }
    return result;
}
