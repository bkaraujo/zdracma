//! How many rows of the other tables point at an account: what stops it from being deleted.
const std = @import("std");

const executors = @import("commons/persistence/repository/executor.zig");
const ids = @import("domain/shared/id.zig");

/// The sum over `account_table.uses`.
// coverage: off
pub fn count(executor: executors.Executor, id: ids.Id) !u64 {
    var buffer: [36]u8 = undefined;
    const key = ids.text(id, &buffer);
    var total: u64 = 0;

    const account_table = @import("infrastructure/persistence/account_table.zig");
    inline for (account_table.uses) |use| total += try one(executor, "select count(*) from " ++ use.table ++ " where " ++ use.column ++ " = $1", key);
    return total;
}

// coverage: off
fn one(executor: executors.Executor, comptime sql: []const u8, key: []const u8) !u64 {
    const cursor = try executor.query(sql, &.{key});
    defer cursor.finish();
    var cell: [1]executors.Cell = undefined;
    if (!try cursor.next(&cell)) return 0;
    return std.fmt.parseInt(u64, cell[0] orelse "0", 10);
}
