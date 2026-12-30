// coverage: off
//! The pieces of the statements of a table (`Sql`), made at compile time from its description: the columns, the primary
//! key and what an update keeps. PostgreSQL placeholders (`$1`). Nothing else spells a table or a column: the SQL of a
//! repository is built from the constants of its `Table`.
const std = @import("std");

const Table = @import("persistence/repository/types.zig").Table;

/// What an insert does when the key is already there: updates the updatable columns, or nothing when there are none.
pub fn conflict(comptime table: Table) []const u8 {
    if (places(table, false).len == 0) return " do nothing";
    return " do update set " ++ assignments(table, true);
}

/// `a = $1, b = $2` for the updatable columns; `excluded.a` instead of the marks for an upsert.
pub fn assignments(comptime table: Table, comptime excluded: bool) []const u8 {
    comptime var result: []const u8 = "";
    inline for (comptime places(table, false), 0..) |column, i| {
        const value = if (excluded) "excluded." ++ table.columns[column] else mark(i + 1);
        result = result ++ (if (i == 0) "" else ", ") ++ table.columns[column] ++ " = " ++ value;
    }
    return result;
}

/// `a = $n and b = $n+1` for the key, its marks after `before` others.
pub fn keyCondition(comptime table: Table, comptime before: usize) []const u8 {
    comptime var result: []const u8 = "";
    inline for (table.primary_keys, 0..) |name, i| {
        result = result ++ (if (i == 0) "" else " and ") ++ name ++ " = " ++ mark(before + i + 1);
    }
    return result;
}

/// The places in `table.columns` of the key (`key`) or of the updatable columns.
pub fn places(comptime table: Table, comptime key: bool) []const usize {
    comptime var result: []const usize = &.{};
    inline for (table.columns, 0..) |column, at| {
        if (contains(table.primary_keys, column) == key and (key or !contains(table.immutable, column))) result = result ++ &[_]usize{at};
    }
    return result;
}

fn contains(comptime names: []const []const u8, comptime wanted: []const u8) bool {
    inline for (names) |name| {
        if (comptime std.mem.eql(u8, name, wanted)) return true;
    }
    return false;
}

pub fn marks(comptime wanted: usize) []const u8 {
    comptime var result: []const u8 = "";
    inline for (0..wanted) |i| result = result ++ (if (i == 0) "" else ", ") ++ mark(i + 1);
    return result;
}

fn mark(comptime n: usize) []const u8 {
    return std.fmt.comptimePrint("${d}", .{n});
}

pub fn joined(comptime names: []const []const u8, comptime separator: []const u8) []const u8 {
    comptime var result: []const u8 = "";
    inline for (names, 0..) |name, i| result = result ++ (if (i == 0) "" else separator) ++ name;
    return result;
}
