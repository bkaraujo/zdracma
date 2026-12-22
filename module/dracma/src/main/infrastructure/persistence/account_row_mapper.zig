//! An `Account` of the chart and a row of `account`: the `Mapping` of the generic repository
//! (`commons/persistence/repository/repository.zig`). The cells come by position, in the order of `columns`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const executors = @import("commons/persistence/repository/executor.zig");
const sqls = @import("commons/persistence/repository/sql.zig");
const Account = @import("domain/ledger/chart.zig").Account;
const kind = @import("domain/ledger/kind.zig");
const ids = @import("domain/shared/id.zig");
const account_table = @import("infrastructure/persistence/account_table.zig");

pub const columns = [_][]const u8{
    account_table.id,
    account_table.ledger,
    account_table.sequence,
    account_table.parent,
    account_table.label,
    account_table.kind,
    account_table.opening_equity,
    account_table.closing_day,
    account_table.due_day,
    account_table.created,
    account_table.updated,
    account_table.inactive,
};

/// An update keeps what the account was born with.
pub const table: sqls.Table = .{
    .name = account_table.name,
    .columns = &columns,
    .primary_keys = &.{account_table.id},
    .immutable = &.{ account_table.ledger, account_table.sequence, account_table.opening_equity, account_table.created },
};

pub const Cells = [columns.len]executors.Cell;
pub const Params = [columns.len]executors.Param;

pub const Error = error{BadRow} || Allocator.Error;

/// What the account keeps (its name) is copied into `arena`.
pub fn map(arena: Allocator, cells: Cells) Error!Account {
    const parent = if (cells[3]) |text| (ids.parse(text) orelse return error.BadRow) else null;
    return .{
        .id = ids.parse(try required(cells[0])) orelse return error.BadRow,
        .sequence = try number(u32, cells[2]) orelse return error.BadRow,
        .parent = parent,
        .name = try arena.dupe(u8, try required(cells[4])),
        .type = kind.fromCode(try required(cells[5])) orelse return error.BadRow,
        .closing_day = try number(u8, cells[7]),
        .due_day = try number(u8, cells[8]),
        .inactive = std.mem.eql(u8, try required(cells[11]), "1"),
    };
}

/// Every column as text; the times are the server's `now`.
pub fn values(arena: Allocator, account: Account) Allocator.Error!Params {
    var written: Params = undefined;
    written[0] = try identifier(arena, account.id);

    const ledgers = @import("infrastructure/persistence/ledger_table.zig");
    written[1] = ledgers.current;
    written[2] = try std.fmt.allocPrint(arena, "{d}", .{account.sequence});
    written[3] = if (account.parent) |parent| try identifier(arena, parent) else null;
    written[4] = account.name;
    written[5] = kind.code(account.type);
    written[6] = "0";
    written[7] = if (account.closing_day) |day| try std.fmt.allocPrint(arena, "{d}", .{day}) else null;
    written[8] = if (account.due_day) |day| try std.fmt.allocPrint(arena, "{d}", .{day}) else null;
    written[9] = "now";
    written[10] = "now";
    written[11] = if (account.inactive) "1" else "0";
    return written;
}

fn identifier(arena: Allocator, id: ids.Id) Allocator.Error![]const u8 {
    var buffer: [36]u8 = undefined;
    return arena.dupe(u8, ids.text(id, &buffer));
}

fn required(cell: executors.Cell) error{BadRow}![]const u8 {
    return cell orelse error.BadRow;
}

/// A whole number of a `numeric` column (the server writes `5`, or `5.0`); null for `NULL`.
fn number(comptime T: type, cell: executors.Cell) error{BadRow}!?T {
    const text = cell orelse return null;
    const whole = text[0 .. std.mem.indexOfScalar(u8, text, '.') orelse text.len];
    return std.fmt.parseInt(T, whole, 10) catch error.BadRow;
}
