//! The methods of `RecordsUseCase`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const entries = @import("application/entries.zig");
const figures = @import("application/records/use_case/figures.zig");
const types = @import("application/records/use_case/types.zig");
const ArchivedProject = types.ArchivedProject;
const Chart = types.Chart;
const Item = types.Item;
const Project = types.Project;
const ProjectCard = types.ProjectCard;
const ProjectGroup = types.ProjectGroup;
const Projects = types.Projects;
const RecordsUseCase = types.RecordsUseCase;
const Row = types.Row;
const Spend = types.Spend;
const texts = @import("commons/text.zig");
const date = @import("commons/time.zig").date;
const reports = @import("domain/projects.zig").report;
const Money = @import("domain/shared.zig").money.Money;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const messages = @import("domain/shared.zig").messages;

/// Plano de contas: the tree, the balances of the accounts of money at the end of `day`, and their sums.
pub fn chart(self: RecordsUseCase, scratch: Allocator, day: date.Date, search: []const u8) Allocator.Error!Chart {
    const tree = &self.ledger.chart;
    const all = try tree.ordered(scratch, try tree.rootIds(scratch));
    const shown = try self.shownOf(scratch, all, search);
    var result: Chart = .{ .day = day, .rows = &.{}, .assets = .{}, .liabilities = .{} };
    var rows: std.ArrayList(Row) = .empty;
    var colors: u32 = 0;
    const after = date.addDays(day, 1);
    for (all) |id| {
        const account = tree.get(id);
        const balance = try balanceOf(self, scratch, account, after);
        if (balance) |found| {
            const side = if (tree.rootOf(account).type == .asset) &result.assets else &result.liabilities;
            side.* = .{ .total = side.total.plus(found), .count = side.count + 1, .inactive = side.inactive + @intFromBool(account.inactive) };
        }
        const colored = figures.colorful(tree, account);
        colors += @intFromBool(colored);
        if (!shown.contains(id)) continue;
        try rows.append(scratch, .{
            .id = id,
            .name = names(self).name(id),
            .depth = figures.depthOf(tree, account),
            .type = account.type,
            .root = account.parent == null,
            .inactive = account.inactive,
            .groups = tree.hasChildren(id),
            .balance = balance,
            .holds = figures.holdsOf(tree, account),
            .room = figures.roomUnder(tree, account),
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

    const project_rules = @import("domain/projects.zig").project;

    const stores = @import("domain/ledger.zig").projects;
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
        const at = figures.groupIndex(groups, listed_project.group);
        if (store.archived.get(listed_project.id)) |on| {
            const group_name = if (at < groups.len) groups[at].name else messages.text("report.project.no_group");
            try archived.append(scratch, .{ .id = listed_project.id, .name = listed_project.name, .group = group_name, .on = on });
            continue;
        }
        const report = try reports.report(self.ledger, scratch, listed_project.id);
        const progress = figures.progressOf(figures.usedOf(report.lines), report.expected);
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
        .name = names(self).name(group.account),
        .color = try self.colorOf(scratch, group.account),
        .expected = group.expected,
        .used = group.spent,
        .progress = figures.progressOf(group.spent, group.expected),
    };
    const listed = try scratch.alloc(Item, report.lines.len);
    var touched: u32 = 0;
    for (listed, report.lines) |*slot, line| {
        touched += @intFromBool(line.entries > 0);
        slot.* = .{
            .id = line.item.id,
            .account = line.item.account,
            .description = line.item.description,
            .category = try categoryOf(self, scratch, line.item.account),
            .color = try self.colorOf(scratch, line.item.account),
            .expected = line.item.expected,
            .used = line.used,
            .entries = line.entries,
        };
    }
    const used = figures.usedOf(report.lines);
    const group = if (found.group) |given| store.groups.get(given) else null;
    return .{
        .id = id,
        .name = found.name,
        .group = found.group,
        .group_name = if (group) |known| known.name else messages.text("report.project.no_group"),
        .archived = store.archived.get(id),
        .expected = report.expected,
        .used = used,
        .progress = figures.progressOf(used, report.expected),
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
    while (!figures.colorful(tree, account)) account = tree.parentOf(account) orelse return 0;
    var index: u32 = 0;
    for (try tree.children(scratch, tree.rootOf(account).id)) |each| {
        index += @intFromBool(figures.colorful(tree, tree.get(each)));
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
        if (wanted.len > 0 and std.mem.indexOf(u8, try texts.normalize(scratch, names(self).name(id)), wanted) == null) continue;
        try shown.put(scratch, id, {});
        while (tree.parentOf(account)) |parent| : (account = parent) try shown.put(scratch, parent.id, {});
    }
    return shown;
}

/// For an account of money, what the legs of it and its subaccounts realized before `day`; none for the others.
fn balanceOf(self: RecordsUseCase, scratch: Allocator, account: anytype, day: date.Date) Allocator.Error!?Money {
    const kinds = @import("domain/ledger.zig").kind;
    if (kinds.flags(account.type).nature != .finance) return null;

    const periods = @import("domain/ledger.zig").period;
    const members = try periods.membersOf(scratch, &self.ledger.chart, &.{account.id});
    return periods.openingOf(self.ledger, &members, day).realized;
}
