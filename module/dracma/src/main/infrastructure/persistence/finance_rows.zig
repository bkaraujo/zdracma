//! The SQL of the ledger chosen in the standalone mode (the schema `finance`) and what it reads into the domain: the
//! columns of the accounts, transactions and legs are those of the Java (the row mappers), with `cod_ledger`; the
//! budgets, projects, groups, items and rules are read here. The times of a new row are `clock_timestamp()`, so that
//! what is written in one change keeps its order when read again.
const std = @import("std");
const Allocator = std.mem.Allocator;

const budgets = @import("domain/budget/budget.zig");
const rules = @import("domain/importing/rule.zig");
const MonthTotal = @import("domain/ledger/ledger.zig").MonthTotal;
const projects = @import("domain/projects/store.zig");
const date = @import("domain/shared/date.zig");
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const accounts = @import("infrastructure/persistence/account_row_mapper.zig");
const texts = @import("infrastructure/persistence/cell_text.zig");
const splits = @import("infrastructure/persistence/split_row_mapper.zig");
const headers = @import("infrastructure/persistence/transaction_row_mapper.zig");

/// What stops a row from being read: a cell missing or not of its type, or no memory.
pub const Error = error{BadRow} || Allocator.Error;

fn joined(comptime columns: []const []const u8) []const u8 {
    comptime var text: []const u8 = "";
    inline for (columns) |column| text = text ++ ", " ++ column;
    return text[2..];
}

/// `$from, $from+1, ...` for `count` parameters.
fn placeholders(comptime from: usize, comptime count: usize) []const u8 {
    comptime var text: []const u8 = "";
    inline for (0..count) |at| text = text ++ std.fmt.comptimePrint(", ${d}", .{from + at});
    return text[2..];
}

// The reading of the ledger `$1`.

/// The last day of the month closed; `NULL` while none is.
pub const closed = "select dat_closed_until from finance.ledger where id_ledger = $1";
/// Whether the user of the session writes in the ledger `$1`.
pub const writes = "select exists (select 1 from finance.writable_ledgers() w where w = $1)";
/// The accounts, in the order of first write.
pub const read_accounts = "select " ++ joined(&accounts.columns) ++ " from finance.account where cod_ledger = $1 order by num_sequence";
/// The transactions without their legs, in the order they were made.
pub const read_transactions = "select " ++ joined(&headers.columns) ++
    " from finance.transaction where cod_ledger = $1 order by tms_created_at, id_transaction";
/// The legs of all the transactions, those of each together and in their order.
pub const read_splits = "select " ++ joined(&splits.columns) ++
    " from finance.transaction_split where cod_ledger = $1 order by cod_transaction, num_split";
/// The items of the budgets, each with its year (`Planned`): ordered by it, as `budgetsOf` needs.
pub const read_budgets = "select b.num_year, i.cod_account, i.num_month, i.dec_amount from finance.budget b " ++
    "join finance.budget_item i on i.cod_budget = b.id_budget where b.cod_ledger = $1 order by b.num_year, i.cod_account, i.num_month";
/// The groups of projects, in the order they were made.
pub const read_groups = "select id_group, txt_name from finance.project_group where cod_ledger = $1 order by tms_created_at, id_group";
/// The projects (`Kept`), each with its group and the day it was archived, `NULL` for none.
pub const read_projects = "select p.id_project, p.txt_name, m.cod_group, p.dat_archived from finance.project p " ++
    "left join finance.project_group_member m on m.cod_project = p.id_project where p.cod_ledger = $1 order by p.tms_created_at, p.id_project";
/// The items of the projects, in the order they were made.
pub const read_items = "select id_item, cod_project, cod_account, txt_description, dec_amount from finance.project_item " ++
    "where cod_ledger = $1 order by tms_created_at, id_item";
/// The rules of the import, in the order they were made.
pub const read_rules = "select id_rule, txt_prefix, cod_account, num_uses, txt_description, txt_note from finance.category_rule " ++
    "where cod_ledger = $1 order by tms_created_at, id_rule";

// The reading of what a screen shows of the ledger `$1`: the totals by month in place of the legs, and only the
// transactions it lists, whole.

/// The columns of a total by month, as `total` reads them.
pub const total_columns = [_][]const u8{
    "cod_account",          "dat_month",        "dec_incoming", "dec_outgoing",        "dec_planned_incoming",
    "dec_planned_outgoing", "dec_installments", "dec_balance",  "dec_balance_planned",
};
/// The totals from the day `$2` to the day `$3`, and of each account the last one before them.
pub const read_totals = "select " ++ joined(&total_columns) ++
    " from finance.account_month where cod_ledger = $1 and dat_month between $2::date and $3::date union all " ++
    "select m.* from finance.account a cross join lateral (select " ++ joined(&total_columns) ++
    " from finance.account_month where cod_ledger = a.cod_ledger and cod_account = a.id_account and dat_month < $2::date " ++
    "order by dat_month desc limit 1) m where a.cod_ledger = $1";
/// The transactions with a leg of the accounts `$4` from the day `$2` to the day `$3`.
pub const of_accounts = "select cod_transaction from finance.transaction_split where cod_ledger = $1 " ++
    "and dat_effective between $2::date and $3::date and cod_account = any ($4::uuid[])";
/// The transaction `$2`.
pub const of_one = "select $2::uuid";
/// The transactions with a leg on an item of a project.
pub const of_items = "select cod_transaction from finance.transaction_split where cod_ledger = $1 and cod_item is not null";
/// Those with a leg on an item of the project `$2`.
pub const of_project = "select cod_transaction from finance.transaction_split where cod_ledger = $1 and cod_item in " ++
    "(select id_item from finance.project_item where cod_ledger = $1 and cod_project = $2)";
/// The transactions with a leg from the day `$2` to the day `$3`.
pub const of_days = "select cod_transaction from finance.transaction_split where cod_ledger = $1 " ++
    "and dat_effective between $2::date and $3::date";
/// The purchases in installments that have one from the day `$2` to the day `$3`, reversed or not.
pub const of_installments = "select s.cod_transaction from finance.transaction_split s join finance.transaction t " ++
    "on t.cod_ledger = s.cod_ledger and t.id_transaction = s.cod_transaction where s.cod_ledger = $1 " ++
    "and s.dat_effective between $2::date and $3::date and s.flg_reversal = 0 and s.dec_amount > 0 " ++
    "and s.num_installment is not null and t.num_installment_total > 1";

/// The transactions whose ids `found` selects.
pub fn listedTransactions(comptime found: []const u8) []const u8 {
    return "select " ++ joined(&headers.columns) ++
        " from finance.transaction where cod_ledger = $1 and id_transaction in (" ++ found ++ ") order by tms_created_at, id_transaction";
}

/// The legs of them.
pub fn listedSplits(comptime found: []const u8) []const u8 {
    return "select " ++ joined(&splits.columns) ++
        " from finance.transaction_split where cod_ledger = $1 and cod_transaction in (" ++ found ++ ") order by cod_transaction, num_split";
}

// The writing: `$1` is the ledger.

/// The end of an upsert: an id that is of another ledger changes nothing there (the ids are keys of the whole table,
/// and the server writes as the owner, whom the policies do not hold).
fn same(comptime table: []const u8) []const u8 {
    return " where finance." ++ table ++ ".cod_ledger = excluded.cod_ledger";
}

/// The parameters of `accounts.values`, the ledger in place of the Java's.
pub const upsert_account = "insert into finance.account (" ++ joined(&accounts.columns) ++ ") values (" ++
    placeholders(1, accounts.columns.len) ++ ") on conflict (id_account) do update set cod_parent = excluded.cod_parent, " ++
    "txt_name = excluded.txt_name, txt_type = excluded.txt_type, num_closing_day = excluded.num_closing_day, " ++
    "num_due_day = excluded.num_due_day, flg_inactive = excluded.flg_inactive, tms_updated_at = now()" ++ same("account");
/// The ledger, then the parameters of `headers.values` without its two times.
pub const upsert_transaction = "insert into finance.transaction (cod_ledger, " ++ joined(headers.columns[0..6]) ++
    ", tms_created_at, tms_updated_at) values (" ++ placeholders(1, 7) ++ ", clock_timestamp(), now()) " ++
    "on conflict (id_transaction) do update set num_installment_total = excluded.num_installment_total, " ++
    "dat_posted_on = excluded.dat_posted_on, txt_name = excluded.txt_name, txt_description = excluded.txt_description, " ++
    "txt_note = excluded.txt_note, tms_updated_at = now()" ++ same("transaction");
/// The accounts the legs were of come back: their totals have to be taken again.
pub const clear_splits = "delete from finance.transaction_split where cod_ledger = $1 and cod_transaction = $2 returning cod_account";
/// The ledger, then the parameters of `splits.values` without its two times.
pub const insert_split = "insert into finance.transaction_split (cod_ledger, " ++ joined(splits.columns[0..11]) ++
    ", tms_created_at, tms_updated_at) values (" ++ placeholders(1, 12) ++ ", clock_timestamp(), now())";
/// The totals by month of the accounts `$2`, taken again from their legs: all the months, so nothing wrong lasts.
pub const clear_totals = "delete from finance.account_month where cod_ledger = $1 and cod_account = any ($2::uuid[])";
pub const sum_totals = "insert into finance.account_month (cod_ledger, " ++ joined(&total_columns) ++ ") select cod_ledger, " ++
    joined(&total_columns) ++ " from finance.account_month_sum where cod_ledger = $1 and cod_account = any ($2::uuid[])";
/// The transaction `$2`, after `clear_splits` took its legs.
pub const delete_transaction = "delete from finance.transaction where cod_ledger = $1 and id_transaction = $2";
/// The version of the ledger one up, whatever it was: the standalone has the database for itself.
pub const advance = "update finance.ledger set num_version = num_version + 1, tms_updated_at = now() where id_ledger = $1";
/// Closes the ledger up to the day `$2`; `NULL` reopens it.
pub const close = "update finance.ledger set dat_closed_until = $2, tms_updated_at = now() where id_ledger = $1";
/// The ledger and the year: the budget goes, its items with it.
pub const clear_budget = "delete from finance.budget where cod_ledger = $1 and num_year = $2";
/// The budget of the year `$2`, still without items.
pub const insert_budget = "insert into finance.budget (cod_ledger, id_budget, num_year) values ($1, gen_random_uuid(), $2)";
/// The ledger, the year, the account, the month and the amount.
pub const insert_budget_item = "insert into finance.budget_item (cod_ledger, cod_budget, cod_account, num_month, dec_amount) " ++
    "select $1, id_budget, $3, $4, $5 from finance.budget where cod_ledger = $1 and num_year = $2";
/// The ledger, the group and its name.
pub const upsert_group = "insert into finance.project_group (cod_ledger, id_group, txt_name, tms_created_at) " ++
    "values ($1, $2, $3, clock_timestamp()) on conflict (id_group) do update set txt_name = excluded.txt_name, tms_updated_at = now()" ++
    same("project_group");
/// The group `$2`.
pub const delete_group = "delete from finance.project_group where cod_ledger = $1 and id_group = $2";
/// The ledger, the project and its name; its group and its archiving are written apart.
pub const upsert_project = "insert into finance.project (cod_ledger, id_project, txt_name, tms_created_at) " ++
    "values ($1, $2, $3, clock_timestamp()) on conflict (id_project) do update set txt_name = excluded.txt_name, tms_updated_at = now()" ++
    same("project");
/// Takes the project `$2` out of its group, before `insert_membership` puts it in the one it has now, if any.
pub const clear_membership = "delete from finance.project_group_member where cod_ledger = $1 and cod_project = $2";
/// Puts the project `$2` in the group `$3`.
pub const insert_membership = "insert into finance.project_group_member (cod_ledger, cod_project, cod_group) values ($1, $2, $3)";
/// The day `$3` the project `$2` was archived; `NULL` reopens it.
pub const archive_project = "update finance.project set dat_archived = $3, tms_updated_at = now() where cod_ledger = $1 and id_project = $2";
/// The project `$2`.
pub const delete_project = "delete from finance.project where cod_ledger = $1 and id_project = $2";
/// The ledger, the item, its project, its account, the description and what it expects.
pub const upsert_item = "insert into finance.project_item (cod_ledger, id_item, cod_project, cod_account, txt_description, dec_amount, " ++
    "tms_created_at) values ($1, $2, $3, $4, $5, $6, clock_timestamp()) on conflict (id_item) do update set cod_project = " ++
    "excluded.cod_project, cod_account = excluded.cod_account, txt_description = excluded.txt_description, " ++
    "dec_amount = excluded.dec_amount, tms_updated_at = now()" ++ same("project_item");
/// The item `$2` of a project.
pub const delete_item = "delete from finance.project_item where cod_ledger = $1 and id_item = $2";
/// The ledger, the rule, its prefix, its account, how many lines it took, its description and its note.
pub const upsert_rule = "insert into finance.category_rule (cod_ledger, id_rule, txt_prefix, cod_account, num_uses, txt_description, " ++
    "txt_note, tms_created_at) values ($1, $2, $3, $4, $5, $6, $7, clock_timestamp()) on conflict (id_rule) do update set " ++
    "txt_prefix = excluded.txt_prefix, cod_account = excluded.cod_account, num_uses = excluded.num_uses, txt_description = " ++
    "excluded.txt_description, txt_note = excluded.txt_note, tms_updated_at = now()" ++ same("category_rule");
/// The rule `$2`.
pub const delete_rule = "delete from finance.category_rule where cod_ledger = $1 and id_rule = $2";
/// The ledger and the ids kept (`{a,b}`): what is not among them goes.
pub const prune_accounts = "delete from finance.account where cod_ledger = $1 and not (id_account = any ($2::uuid[]))";
pub const prune_items = "delete from finance.project_item where cod_ledger = $1 and not (id_item = any ($2::uuid[]))";
pub const prune_rules = "delete from finance.category_rule where cod_ledger = $1 and not (id_rule = any ($2::uuid[]))";
/// The rules left let go of the accounts not among `$2`, or they would go with them.
pub const release_rules = "update finance.category_rule set cod_account = null, tms_updated_at = now() where cod_ledger = $1 " ++
    "and not (cod_account = any ($2::uuid[]))";
/// The transactions of the ledger with a leg on an account not among `$2`.
pub const touched = "select distinct cod_transaction from finance.transaction_split where cod_ledger = $1 " ++
    "and not (cod_account = any ($2::uuid[]))";
/// The years of the budgets of the ledger.
pub const budget_years = "select num_year from finance.budget where cod_ledger = $1";

/// `{id,id,...}`: an array of uuid in text.
pub fn array(scratch: Allocator, list: []const Id) Allocator.Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.append(scratch, '{');
    for (list, 0..) |each, at| {
        if (at > 0) try out.append(scratch, ',');
        var buffer: [36]u8 = undefined;
        try out.appendSlice(scratch, ids.text(each, &buffer));
    }
    try out.append(scratch, '}');
    return out.items;
}

/// `t` of a boolean of the server.
pub fn flagOf(cell: ?[]const u8) bool {
    return std.mem.eql(u8, cell orelse "", "t");
}

pub fn id(cell: ?[]const u8) Error!Id {
    return ids.parse(cell orelse return error.BadRow) orelse error.BadRow;
}

fn optionalId(cell: ?[]const u8) Error!?Id {
    return if (cell) |text| try id(text) else null;
}

pub fn total(_: Allocator, cells: [total_columns.len]?[]const u8) Error!MonthTotal {
    return .{
        .account = try id(cells[0]),
        .month = date.monthOf(try texts.keptDay(cells[1] orelse return error.BadRow)),
        .incoming = .of(try amount(cells[2])),
        .outgoing = .of(try amount(cells[3])),
        .planned_incoming = .of(try amount(cells[4])),
        .planned_outgoing = .of(try amount(cells[5])),
        .installments = .of(try amount(cells[6])),
        .balance = .of(try amount(cells[7])),
        .balance_planned = .of(try amount(cells[8])),
    };
}

/// The cents of a value there must be.
fn amount(cell: ?[]const u8) Error!i64 {
    return texts.cents(cell orelse return error.BadRow);
}

/// A line of a budget: its year, and the item.
pub const Planned = struct { year: u16, item: budgets.Item };

pub fn planned(cells: [4]?[]const u8) Error!Planned {
    const month = try texts.whole(u8, cells[2] orelse return error.BadRow);
    if (month < 1 or month > 12) return error.BadRow;
    return .{
        .year = try texts.whole(u16, cells[0] orelse return error.BadRow),
        .item = .{ .account = try id(cells[1]), .month = month, .amount = .of(try texts.cents(cells[3] orelse return error.BadRow)) },
    };
}

pub fn group(scratch: Allocator, cells: [2]?[]const u8) Error!projects.Group {
    return .{ .id = try id(cells[0]), .name = try scratch.dupe(u8, cells[1] orelse return error.BadRow) };
}

/// A project, and the day it was archived.
pub const Kept = struct { project: projects.Project, archived: ?date.Date };

pub fn project(scratch: Allocator, cells: [4]?[]const u8) Error!Kept {
    return .{
        .project = .{ .id = try id(cells[0]), .name = try scratch.dupe(u8, cells[1] orelse return error.BadRow), .group = try optionalId(cells[2]) },
        .archived = if (cells[3]) |text| try texts.day(text) else null,
    };
}

pub fn item(scratch: Allocator, cells: [5]?[]const u8) Error!projects.Item {
    return .{
        .id = try id(cells[0]),
        .project = try id(cells[1]),
        .account = try id(cells[2]),
        .description = try scratch.dupe(u8, cells[3] orelse return error.BadRow),
        .expected = .of(try texts.cents(cells[4] orelse return error.BadRow)),
    };
}

pub fn rule(scratch: Allocator, cells: [6]?[]const u8) Error!rules.Rule {
    return .{
        .id = try id(cells[0]),
        .prefix = try scratch.dupe(u8, cells[1] orelse return error.BadRow),
        .category = try optionalId(cells[2]),
        .uses = try texts.whole(u32, cells[3] orelse return error.BadRow),
        .description = if (cells[4]) |text| try scratch.dupe(u8, text) else null,
        .note = if (cells[5]) |text| try scratch.dupe(u8, text) else null,
    };
}

/// The budgets of `lines`, which come ordered by year.
pub fn budgetsOf(scratch: Allocator, lines: []const Planned) Allocator.Error![]const budgets.Budget {
    var found: std.ArrayList(budgets.Budget) = .empty;
    var start: usize = 0;
    while (start < lines.len) {
        var end = start;
        while (end < lines.len and lines[end].year == lines[start].year) end += 1;
        const list = try scratch.alloc(budgets.Item, end - start);
        for (list, lines[start..end]) |*slot, line| slot.* = line.item;
        try found.append(scratch, .{ .year = lines[start].year, .items = list });
        start = end;
    }
    return found.items;
}
