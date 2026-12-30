// coverage: off
//! The statements of a table, made at compile time from its description: the columns, the primary key and what an update
//! keeps. PostgreSQL placeholders (`$1`). Nothing else spells a table or a column: the SQL of a repository is built from
//! the constants of its `Table`.

/// What `Sql` needs to know of a table; without a `schema`, the statements name the table alone.
pub const Table = struct {
    schema: ?[]const u8 = null,
    name: []const u8,
    columns: []const []const u8,
    primary_keys: []const []const u8,
    /// Columns an update leaves as they are (`tms_created_at`, a reference that never changes).
    immutable: []const []const u8 = &.{},
};

pub fn Sql(comptime table: Table) type {
    return struct {
        /// `schema.table`, or `table` without a schema: the name every statement uses.
        pub const qualified = if (table.schema) |schema| schema ++ "." ++ table.name else table.name;
        pub const column_list = joined(table.columns, ", ");

        /// The columns an update writes: neither of the key nor immutable. Their places in `table.columns` are `updatable_index`.
        pub const updatable_index = places(false);
        pub const key_index = places(true);

        pub const select_all = "select " ++ column_list ++ " from " ++ qualified;
        pub const select_by_key = select_all ++ " where " ++ keyCondition(0);
        pub const exists_by_key = "select 1 from " ++ qualified ++ " where " ++ keyCondition(0);
        pub const count = "select count(*) from " ++ qualified;
        pub const insert = "insert into " ++ qualified ++ " (" ++ column_list ++ ") values (" ++ marks(table.columns.len) ++ ")";
        pub const update = "update " ++ qualified ++ " set " ++ assignments(false) ++ " where " ++ keyCondition(updatable_index.len);
        pub const upsert = insert ++ " on conflict (" ++ joined(table.primary_keys, ", ") ++ ")" ++ conflict();
        pub const delete = "delete from " ++ qualified ++ " where " ++ keyCondition(0);

        /// The select of every row that `tail` (a condition, an `order by`) bounds.
        pub fn selectWhere(comptime tail: []const u8) []const u8 {
            return select_all ++ " where " ++ tail;
        }

        fn conflict() []const u8 {
            if (updatable_index.len == 0) return " do nothing";
            return " do update set " ++ assignments(true);
        }

        /// `a = $1, b = $2` for the updatable columns; `excluded.a` instead of the marks for an upsert.
        fn assignments(comptime excluded: bool) []const u8 {
            comptime var result: []const u8 = "";
            inline for (updatable_index, 0..) |column, i| {
                const value = if (excluded) "excluded." ++ table.columns[column] else mark(i + 1);
                result = result ++ (if (i == 0) "" else ", ") ++ table.columns[column] ++ " = " ++ value;
            }
            return result;
        }

        /// `a = $n and b = $n+1` for the key, its marks after `before` others.
        fn keyCondition(comptime before: usize) []const u8 {
            comptime var result: []const u8 = "";
            inline for (table.primary_keys, 0..) |name, i| {
                result = result ++ (if (i == 0) "" else " and ") ++ name ++ " = " ++ mark(before + i + 1);
            }
            return result;
        }

        /// The places in `table.columns` of the key (`key`) or of the updatable columns.
        fn places(comptime key: bool) []const usize {
            comptime var result: []const usize = &.{};
            inline for (table.columns, 0..) |column, at| {
                if (contains(table.primary_keys, column) == key and (key or !contains(table.immutable, column))) result = result ++ &[_]usize{at};
            }
            return result;
        }

        fn contains(comptime names: []const []const u8, comptime wanted: []const u8) bool {
            inline for (names) |name| {
                if (comptime eql(name, wanted)) return true;
            }
            return false;
        }

        fn eql(comptime a: []const u8, comptime b: []const u8) bool {
            return @import("std").mem.eql(u8, a, b);
        }

        fn marks(comptime count_: usize) []const u8 {
            comptime var result: []const u8 = "";
            inline for (0..count_) |i| result = result ++ (if (i == 0) "" else ", ") ++ mark(i + 1);
            return result;
        }

        fn mark(comptime n: usize) []const u8 {
            return @import("std").fmt.comptimePrint("${d}", .{n});
        }

        fn joined(comptime names: []const []const u8, comptime separator: []const u8) []const u8 {
            comptime var result: []const u8 = "";
            inline for (names, 0..) |name, i| result = result ++ (if (i == 0) "" else separator) ++ name;
            return result;
        }
    };
}
