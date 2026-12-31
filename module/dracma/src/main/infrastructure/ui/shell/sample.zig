//! A ledger of example, for a first look at the screens: accounts like the prototype's, and the movements of the last
//! five months up to `today` (later days of this month and the next month, planned), with purchases in installments.
const std = @import("std");
const Allocator = std.mem.Allocator;

const charts = @import("domain/ledger/chart.zig");
const kind = @import("domain/ledger/kind.zig");
const model = @import("domain/ledger/transaction.zig");
const links = @import("domain/projects/link.zig");
const date = @import("domain/shared.zig").date;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const messages = @import("domain/shared.zig").messages;
const actions = @import("infrastructure/ui/shell/actions.zig");
const books = @import("infrastructure/ui/shell/book.zig");
const Book = books.Book;

/// The ledger does not take the example: it has transactions, a month to fill is closed, or a change was refused.
pub const Error = error{Refused};

/// The accounts of the example, as the rest of the file names them until each has its id.
const Key = enum {
    banks,
    nubank,
    itau,
    wallet,
    investments,
    broker,
    cards,
    card,
    work,
    salary,
    yields,
    housing,
    rent,
    condo,
    power,
    food,
    market,
    restaurants,
    transport,
    fuel,
    rides,
    health,
    pharmacy,
    insurance,
    leisure,
    streaming,
    travel,
    education,
    courses,
    home,
    appliances,
};

/// What an account goes under: the root of a type, or another account of the example, which comes before it.
const Parent = union(enum) { root: kind.Type, key: Key };

/// An account to create; `closing` and `due` are days of the month, of a card.
const Entry = struct { key: Key, parent: Parent, type: kind.Type, name: []const u8, closing: ?u8 = null, due: ?u8 = null };

/// The chart of the example, each account after the one it goes under: they are created in this order.
const entries = [_]Entry{
    .{ .key = .banks, .parent = .{ .root = .asset }, .type = .asset, .name = messages.text("shell.sample.banks") },
    .{ .key = .nubank, .parent = .{ .key = .banks }, .type = .bank, .name = messages.text("shell.sample.nubank") },
    .{ .key = .itau, .parent = .{ .key = .banks }, .type = .bank, .name = messages.text("shell.sample.itau") },
    .{ .key = .wallet, .parent = .{ .key = .banks }, .type = .cash, .name = messages.text("shell.sample.wallet") },
    .{ .key = .investments, .parent = .{ .root = .asset }, .type = .asset, .name = messages.text("shell.sample.investments") },
    .{ .key = .broker, .parent = .{ .key = .investments }, .type = .broker, .name = messages.text("shell.sample.broker") },
    .{ .key = .cards, .parent = .{ .root = .liability }, .type = .liability, .name = messages.text("shell.sample.cards") },
    .{ .key = .card, .parent = .{ .key = .cards }, .type = .credit, .name = messages.text("shell.sample.card"), .closing = 3, .due = 10 },
    .{ .key = .work, .parent = .{ .root = .income }, .type = .income, .name = messages.text("shell.sample.work") },
    .{ .key = .salary, .parent = .{ .key = .work }, .type = .income, .name = messages.text("shell.sample.salary") },
    .{ .key = .yields, .parent = .{ .key = .work }, .type = .income, .name = messages.text("shell.sample.yields") },
    .{ .key = .housing, .parent = .{ .root = .expense }, .type = .expense, .name = messages.text("shell.sample.housing") },
    .{ .key = .rent, .parent = .{ .key = .housing }, .type = .expense, .name = messages.text("shell.sample.rent") },
    .{ .key = .condo, .parent = .{ .key = .housing }, .type = .expense, .name = messages.text("shell.sample.condo") },
    .{ .key = .power, .parent = .{ .key = .housing }, .type = .expense, .name = messages.text("shell.sample.power") },
    .{ .key = .food, .parent = .{ .root = .expense }, .type = .expense, .name = messages.text("shell.sample.food") },
    .{ .key = .market, .parent = .{ .key = .food }, .type = .expense, .name = messages.text("shell.sample.market") },
    .{ .key = .restaurants, .parent = .{ .key = .food }, .type = .expense, .name = messages.text("shell.sample.restaurants") },
    .{ .key = .transport, .parent = .{ .root = .expense }, .type = .expense, .name = messages.text("shell.sample.transport") },
    .{ .key = .fuel, .parent = .{ .key = .transport }, .type = .expense, .name = messages.text("shell.sample.fuel") },
    .{ .key = .rides, .parent = .{ .key = .transport }, .type = .expense, .name = messages.text("shell.sample.rides") },
    .{ .key = .health, .parent = .{ .root = .expense }, .type = .expense, .name = messages.text("shell.sample.health") },
    .{ .key = .pharmacy, .parent = .{ .key = .health }, .type = .expense, .name = messages.text("shell.sample.pharmacy") },
    .{ .key = .insurance, .parent = .{ .key = .health }, .type = .expense, .name = messages.text("shell.sample.insurance") },
    .{ .key = .leisure, .parent = .{ .root = .expense }, .type = .expense, .name = messages.text("shell.sample.leisure") },
    .{ .key = .streaming, .parent = .{ .key = .leisure }, .type = .expense, .name = messages.text("shell.sample.streaming") },
    .{ .key = .travel, .parent = .{ .key = .leisure }, .type = .expense, .name = messages.text("shell.sample.travel") },
    .{ .key = .education, .parent = .{ .root = .expense }, .type = .expense, .name = messages.text("shell.sample.education") },
    .{ .key = .courses, .parent = .{ .key = .education }, .type = .expense, .name = messages.text("shell.sample.courses") },
    .{ .key = .home, .parent = .{ .root = .expense }, .type = .expense, .name = messages.text("shell.sample.home") },
    .{ .key = .appliances, .parent = .{ .key = .home }, .type = .expense, .name = messages.text("shell.sample.appliances") },
};

/// One movement of every month: on `day`, `cents` (plus `step` times a number of 0 to 4 that changes by month).
const Monthly = struct { name: []const u8, day: u8, from: Key, to: Key, cents: i64, step: i64 = 0 };

/// What repeats every month, from five months ago to the next one (`months`).
const monthly = [_]Monthly{
    .{ .name = messages.text("shell.sample.salary"), .day = 5, .from = .salary, .to = .nubank, .cents = 850000 },
    .{ .name = messages.text("shell.sample.entry.transfer"), .day = 6, .from = .nubank, .to = .itau, .cents = 75000 },
    .{ .name = messages.text("shell.sample.entry.withdrawal"), .day = 6, .from = .nubank, .to = .wallet, .cents = 15000 },
    .{ .name = messages.text("shell.sample.rent"), .day = 8, .from = .nubank, .to = .rent, .cents = 220000 },
    .{ .name = messages.text("shell.sample.condo"), .day = 8, .from = .nubank, .to = .condo, .cents = 65000 },
    .{ .name = messages.text("shell.sample.entry.invoice"), .day = 10, .from = .nubank, .to = .card, .cents = 180000, .step = 9000 },
    .{ .name = messages.text("shell.sample.entry.power"), .day = 15, .from = .itau, .to = .power, .cents = 18000, .step = 2150 },
    .{ .name = messages.text("shell.sample.insurance"), .day = 12, .from = .itau, .to = .insurance, .cents = 48000 },
    .{ .name = messages.text("shell.sample.market"), .day = 6, .from = .card, .to = .market, .cents = 62000, .step = 7310 },
    .{ .name = messages.text("shell.sample.market"), .day = 20, .from = .card, .to = .market, .cents = 41000, .step = 5120 },
    .{ .name = messages.text("shell.sample.entry.restaurant"), .day = 14, .from = .card, .to = .restaurants, .cents = 9800, .step = 3270 },
    .{ .name = messages.text("shell.sample.entry.fuel"), .day = 17, .from = .card, .to = .fuel, .cents = 25000, .step = 1990 },
    .{ .name = messages.text("shell.sample.entry.rides"), .day = 22, .from = .nubank, .to = .rides, .cents = 6500, .step = 1420 },
    .{ .name = messages.text("shell.sample.pharmacy"), .day = 25, .from = .wallet, .to = .pharmacy, .cents = 4500, .step = 2600 },
    .{ .name = messages.text("shell.sample.streaming"), .day = 2, .from = .card, .to = .streaming, .cents = 5590 },
    .{ .name = messages.text("shell.sample.entry.yield"), .day = 28, .from = .yields, .to = .broker, .cents = 12000, .step = 830 },
};

/// A purchase on the card in installments, `back` months ago, on an item of a project or not.
const Purchase = struct { name: []const u8, back: i32, day: u8, to: Key, cents: i64, installments: u16, item: ?Shelf = null };

/// The purchases in installments; those with an `item` also count in its project.
const purchases = [_]Purchase{
    .{
        .name = messages.text("shell.sample.item.notebook"),
        .back = 4,
        .day = 18,
        .to = .appliances,
        .cents = 480000,
        .installments = 10,
        .item = .notebook,
    },
    .{
        .name = messages.text("shell.sample.item.fridge"),
        .back = 2,
        .day = 9,
        .to = .appliances,
        .cents = 360000,
        .installments = 12,
        .item = .fridge,
    },
    .{ .name = messages.text("shell.sample.entry.course"), .back = 1, .day = 3, .to = .courses, .cents = 120000, .installments = 6 },
    .{ .name = messages.text("shell.sample.item.tickets"), .back = 0, .day = 1, .to = .travel, .cents = 210000, .installments = 5, .item = .tickets },
};

/// The groups of projects, the projects (the last one archived) and their items.
const group_names = [_][]const u8{ messages.text("shell.sample.home"), messages.text("shell.sample.travel") };

/// A project to create; `group` is its place in `group_names`.
const Planning = struct { name: []const u8, group: usize };

/// The projects of the example; `written` archives the last one.
const project_plans = [_]Planning{
    .{ .name = messages.text("shell.sample.project.kitchen"), .group = 0 },
    .{ .name = messages.text("shell.sample.project.vacation"), .group = 1 },
    .{ .name = messages.text("shell.sample.project.office"), .group = 0 },
};

/// The items of the projects, as the rest of the file names them until each has its id.
const Shelf = enum { fridge, stove, cabinets, tickets, lodging, notebook };

/// An item to create: `project` is its place in `project_plans`, `to` its account, `cents` what it is expected to cost.
const Thing = struct { project: usize, name: []const u8, to: Key, cents: i64 };

/// What each item of the example is.
const things = std.enums.EnumArray(Shelf, Thing).init(.{
    .fridge = .{ .project = 0, .name = messages.text("shell.sample.item.fridge"), .to = .appliances, .cents = 380000 },
    .stove = .{ .project = 0, .name = messages.text("shell.sample.item.stove"), .to = .appliances, .cents = 150000 },
    .cabinets = .{ .project = 0, .name = messages.text("shell.sample.item.cabinets"), .to = .appliances, .cents = 420000 },
    .tickets = .{ .project = 1, .name = messages.text("shell.sample.item.tickets"), .to = .travel, .cents = 200000 },
    .lodging = .{ .project = 1, .name = messages.text("shell.sample.item.lodging"), .to = .travel, .cents = 180000 },
    .notebook = .{ .project = 2, .name = messages.text("shell.sample.item.notebook"), .to = .appliances, .cents = 500000 },
});

/// The ids the projects, in the order of `project_plans`, and the items got.
const Shelves = struct { projects: [project_plans.len]Id, items: std.enums.EnumArray(Shelf, Id) };

/// Fills `book`, a ledger without transactions. A year already planned keeps its budget, and what has a name of the
/// example stays as it is: the one of the example takes another. Nothing is written over a month closed. A ledger kept
/// off the thread of the window takes the example as one change.
pub fn fill(book: *Book, scratch: Allocator, today: date.Date) !void {
    if (!book.deferred()) return written(book, scratch, today);
    var list: std.ArrayList(@import("domain/replication/event.zig").Payload) = .empty;
    var draft = try book.draft(scratch, .{ .arena = scratch, .list = &list });
    defer draft.close();
    try written(&draft, scratch, today);
    if (try book.write(scratch, list.items) != null) return error.Refused;
}

fn written(book: *Book, scratch: Allocator, today: date.Date) !void {
    if (book.ledger().transactions.all().len > 0) return error.Refused;
    if (book.ledger().isClosed(date.first(date.plus(date.monthOf(today), -5)))) return error.Refused;
    var found: std.enums.EnumArray(Key, Id) = .initUndefined();

    const chart_edit = @import("domain/ledger/chart_edit.zig");
    for (entries) |entry| {
        const id = ids.random(book.io);
        const parent = switch (entry.parent) {
            .root => |root| rootOf(&book.ledger().chart, root),
            .key => |key| found.get(key),
        };
        var spec: chart_edit.CreateSpec = .{ .id = id, .name = entry.name, .type = entry.type, .parent = parent };
        spec.closing_day = entry.closing;
        spec.due_day = entry.due;
        var turn: u32 = 0;
        while (try taken(try actions.createAccount(book, scratch, spec))) : (turn += 1) spec.name = try another(scratch, entry.name, turn);
        found.set(entry.key, id);
    }
    try months(book, scratch, today, &found);
    const shelves = try shelve(book, scratch, &found);
    for (purchases) |purchase| try buy(book, scratch, today, .{ .found = &found, .shelves = &shelves }, purchase);
    const last = shelves.projects[project_plans.len - 1];
    try expectDone(try actions.archiveProject(book, scratch, last, .{ .year = today.year, .month = today.month, .day = 1 }));
    if (book.ledger().budgets.get(today.year).items.len == 0) try plan(book, scratch, today.year, &found);
}

/// The groups, projects and items of the example.
fn shelve(book: *Book, scratch: Allocator, found: *const std.enums.EnumArray(Key, Id)) !Shelves {
    var groups: [group_names.len]Id = undefined;
    for (&groups, group_names) |*id, name| {
        id.* = ids.random(book.io);
        var turn: u32 = 0;
        var free = name;
        while (try taken(try actions.saveGroup(book, scratch, id.*, free))) : (turn += 1) free = try another(scratch, name, turn);
    }
    var result: Shelves = .{ .projects = undefined, .items = .initUndefined() };
    for (&result.projects, project_plans) |*id, each| {
        id.* = ids.random(book.io);
        var turn: u32 = 0;
        var free = each.name;
        const group = groups[each.group];
        while (try taken(try actions.saveProject(book, scratch, id.*, free, group))) : (turn += 1) free = try another(scratch, each.name, turn);
    }

    const Item = @import("domain/projects/item.zig").Spec;
    for (std.enums.values(Shelf)) |shelf| {
        const thing = things.get(shelf);
        const id = ids.random(book.io);
        const project = result.projects[thing.project];
        const spec: Item = .{ .id = id, .project = project, .account = found.get(thing.to), .description = thing.name, .expected = .of(thing.cents) };
        try expectDone(try actions.saveItem(book, scratch, spec, true));
        result.items.set(shelf, id);
    }
    return result;
}

/// What is planned each month of the year, in cents.
const Planned = struct { key: Key, cents: i64 };

/// The budget of the example, one amount for each account, the same every month.
const planned = [_]Planned{
    .{ .key = .salary, .cents = 850000 },   .{ .key = .yields, .cents = 10000 },     .{ .key = .rent, .cents = 220000 },
    .{ .key = .condo, .cents = 65000 },     .{ .key = .power, .cents = 20000 },      .{ .key = .market, .cents = 110000 },
    .{ .key = .restaurants, .cents = 15000 }, .{ .key = .fuel, .cents = 26000 },     .{ .key = .rides, .cents = 8000 },
    .{ .key = .pharmacy, .cents = 6000 },   .{ .key = .insurance, .cents = 48000 },  .{ .key = .streaming, .cents = 5590 },
    .{ .key = .courses, .cents = 20000 },   .{ .key = .travel, .cents = 30000 },     .{ .key = .appliances, .cents = 50000 },
};

/// The budget of `year`: the same each month.
fn plan(book: *Book, scratch: Allocator, year: u16, found: *const std.enums.EnumArray(Key, Id)) !void {
    const budgets = @import("domain/budget/budget.zig");
    var items: std.ArrayList(budgets.Item) = .empty;
    for (planned) |each| {
        for (1..13) |month| try items.append(scratch, .{ .account = found.get(each.key), .month = @intCast(month), .amount = .of(each.cents) });
    }
    try expectDone(try actions.saveBudget(book, scratch, .{ .year = year, .items = items.items }));
}

fn months(book: *Book, scratch: Allocator, today: date.Date, found: *const std.enums.EnumArray(Key, Id)) !void {
    var back: i32 = -5;
    while (back <= 1) : (back += 1) {
        const month = date.plus(date.monthOf(today), back);
        for (monthly, 0..) |entry, index| {
            const day: date.Date = .{ .year = month.year, .month = month.month, .day = @min(entry.day, date.daysIn(month)) };
            const turn: i64 = @mod(@as(i64, back) * 3 + @as(i64, @intCast(index)), 5);
            const legs = pair(book.io, found.get(entry.from), found.get(entry.to), entry.cents + entry.step * turn);
            try pay(book, scratch, .{ .name = entry.name, .day = day, .realized = date.order(day, today) != .gt, .legs = &legs });
        }
    }
}

/// A transaction to write; `plan` is how many installments it is paid in, null when it is not.
const Payment = struct { name: []const u8, day: date.Date, realized: bool, legs: []const model.Leg, plan: ?u16 = null };

fn pay(book: *Book, scratch: Allocator, payment: Payment) !void {
    try payOn(book, scratch, payment, &.{});
}

/// With the rows of the legs on items.
fn payOn(book: *Book, scratch: Allocator, payment: Payment, rows: []const links.Row) !void {
    const project_entries = @import("domain/projects/entry.zig");
    const spec: project_entries.Spec = .{ .change = .{ .create = .{
        .id = ids.random(book.io),
        .description = payment.name,
        .date = payment.day,
        .realized = payment.realized,
        .plan = if (payment.plan) |total| .{ .total = total } else null,
        .legs = payment.legs,
        .source = .{ .random = book.io },
    } }, .rows = rows };
    try expectDone(try actions.enter(book, scratch, spec));
}

/// The ids of what was already created, for a purchase to point to: the accounts, and the projects and their items.
const Found = struct { found: *const std.enums.EnumArray(Key, Id), shelves: *const Shelves };

fn buy(book: *Book, scratch: Allocator, today: date.Date, found: Found, purchase: Purchase) !void {
    const month = date.plus(date.monthOf(today), -purchase.back);
    const day: date.Date = .{ .year = month.year, .month = month.month, .day = purchase.day };
    const to = found.found.get(purchase.to);
    const legs = pair(book.io, found.found.get(.card), to, purchase.cents);
    const payment: Payment = .{ .name = purchase.name, .day = day, .realized = true, .legs = &legs, .plan = purchase.installments };
    const shelf = purchase.item orelse return pay(book, scratch, payment);
    const project = found.shelves.projects[things.get(shelf).project];
    const item = found.shelves.items.get(shelf);
    try payOn(book, scratch, payment, &.{.{ .account = to, .link = .{ .on = .{ .project = project, .item = item } } }});
}

fn pair(io: std.Io, from: Id, to: Id, cents: i64) [2]model.Leg {
    return .{
        .{ .id = ids.random(io), .account = from, .direction = .outgoing, .amount = .of(cents) },
        .{ .id = ids.random(io), .account = to, .direction = .incoming, .amount = .of(cents) },
    };
}

/// The root of `wanted`.
pub fn rootOf(chart: *const charts.Chart, wanted: kind.Type) Id {
    for (chart.accounts.values()) |account| {
        if (account.parent == null and account.type == wanted) return account.id;
    }
    return @splat(0);
}

/// Whether what was refused is only its name, which is of another.
fn taken(refused: anytype) Error!bool {
    const found = refused orelse return false;
    for ([_][]const u8{ "account.name.duplicate", "project.name.repeated", "project.group.name.repeated" }) |key| {
        if (std.mem.eql(u8, found.key, key)) return true;
    }
    return error.Refused;
}

/// "Moradia (exemplo)", then "Moradia (exemplo 2)".
fn another(scratch: Allocator, name: []const u8, turn: u32) ![]const u8 {
    const i18n = @import("commons/i18n.zig");
    if (turn == 0) return messages.fill(scratch, "shell.sample.another", &.{.{ .name = "name", .value = .{ .text = name } }});
    const args = [_]i18n.Arg{ .{ .name = "name", .value = .{ .text = name } }, .{ .name = "turn", .value = .{ .plain = turn + 1 } } };
    return messages.fill(scratch, "shell.sample.another.many", &args);
}

fn expectDone(refused: anytype) Error!void {
    if (refused != null) return error.Refused;
}
