//! The repository of one table, generic over its entity (the `JDBCRepository` of the Java): the CRUD comes from the
//! description of the table, and the entity comes in and out through a `Mapping`, which is a type with:
//!
//! - `table: sql.Table`: the name, the columns, the key and the immutable columns;
//! - `map(arena, cells) !T`: a row, its cells in the order of `table.columns`, into an entity; what it keeps is copied into `arena`;
//! - `values(arena, entity) ![columns]Param` (optional): the way back, every column as text. Without it the repository only
//!   reads, and calling a write is a compile error.
//!
//! Own SQL, for what the CRUD does not: `findWhere` takes a condition (and an `order by`) built from the constants of the table.
//! A repository never opens a transaction: the use case does.
const std = @import("std");
const Allocator = std.mem.Allocator;

const executors = @import("persistence/repository/executor.zig");
const Executor = executors.Executor;
const Param = executors.Param;

pub fn Repository(comptime T: type, comptime Mapping: type) type {
    const sqls = @import("persistence/repository/sql.zig");
    const table: sqls.Table = Mapping.table;
    const sql = sqls.Sql(table);
    const columns = table.columns.len;
    const keys = table.primary_keys.len;

    return struct {
        const Self = @This();

        executor: Executor,

        pub fn findAll(self: Self, arena: Allocator) ![]const T {
            return self.read(arena, sql.select_all, &.{});
        }

        /// The rows of the table that `tail` bounds: `column ++ " = $1 order by " ++ other`.
        pub fn findWhere(self: Self, arena: Allocator, comptime tail: []const u8, params: []const Param) ![]const T {
            return self.read(arena, sql.selectWhere(tail), params);
        }

        pub fn findById(self: Self, arena: Allocator, key: [keys]Param) !?T {
            const found = try self.read(arena, sql.select_by_key, &key);
            return if (found.len == 0) null else found[0];
        }

        pub fn exists(self: Self, key: [keys]Param) !bool {
            const cursor = try self.executor.query(sql.exists_by_key, &key);
            defer cursor.finish();
            var cell: [1]executors.Cell = undefined;
            return cursor.next(&cell);
        }

        pub fn count(self: Self) !u64 {
            const cursor = try self.executor.query(sql.count, &.{});
            defer cursor.finish();
            var cell: [1]executors.Cell = undefined;
            if (!try cursor.next(&cell)) return 0;
            return std.fmt.parseInt(u64, cell[0] orelse "0", 10);
        }

        pub fn insert(self: Self, arena: Allocator, entity: T) !void {
            try self.executor.exec(sql.insert, &try values(arena, entity));
        }

        /// Writes the columns that are neither of the key nor immutable, of the row of the key.
        pub fn update(self: Self, arena: Allocator, entity: T) !void {
            if (sql.updatable_index.len == 0) @compileError("the table has nothing to update");
            const written = try values(arena, entity);
            var params: [sql.updatable_index.len + keys]Param = undefined;
            inline for (sql.updatable_index, 0..) |column, i| params[i] = written[column];
            inline for (sql.key_index, 0..) |column, i| params[sql.updatable_index.len + i] = written[column];
            try self.executor.exec(sql.update, &params);
        }

        /// Inserts, or updates the row of the same key (`on conflict`).
        pub fn save(self: Self, arena: Allocator, entity: T) !void {
            try self.executor.exec(sql.upsert, &try values(arena, entity));
        }

        pub fn deleteById(self: Self, key: [keys]Param) !void {
            try self.executor.exec(sql.delete, &key);
        }

        fn read(self: Self, arena: Allocator, query: []const u8, params: []const Param) ![]const T {
            const cursor = try self.executor.query(query, params);
            defer cursor.finish();
            var rows: std.ArrayList(T) = .empty;
            var cells: [columns]executors.Cell = undefined;
            while (try cursor.next(&cells)) try rows.append(arena, try Mapping.map(arena, cells));
            return rows.items;
        }

        fn values(arena: Allocator, entity: T) ![columns]Param {
            if (!@hasDecl(Mapping, "values")) @compileError("this repository only reads: its Mapping has no `values`");
            return Mapping.values(arena, entity);
        }
    };
}
