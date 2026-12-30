//! The functions of `Repository(T, Mapping)`, the repository of one table, generic over its entity (the `JDBCRepository`
//! of the Java): the CRUD comes from the description of the table, and the entity comes in and out through a `Mapping`,
//! which is a type with:
//!
//! - `table: Table`: the name, the columns, the key and the immutable columns;
//! - `map(arena, cells) !T`: a row, its cells in the order of `table.columns`, into an entity; what it keeps is copied into `arena`;
//! - `values(arena, entity) ![columns]Param` (optional): the way back, every column as text. Without it the repository only
//!   reads, and calling a write is a compile error.
//!
//! Own SQL, for what the CRUD does not: `findWhere` takes a condition (and an `order by`) built from the constants of the table.
//! A repository never opens a transaction: the use case does. `self` is a pointer to a `Repository` of any type.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("persistence/repository/types.zig");

pub fn findAll(self: anytype, arena: Allocator) ![]const @TypeOf(self.*).Entity {
    return read(self, arena, @TypeOf(self.*).sql.select_all, &.{});
}

/// The rows of the table that `tail` bounds: `column ++ " = $1 order by " ++ other`.
pub fn findWhere(self: anytype, arena: Allocator, comptime tail: []const u8, params: []const types.Param) ![]const @TypeOf(self.*).Entity {
    return read(self, arena, comptime @TypeOf(self.*).sql.selectWhere(tail), params);
}

pub fn findById(self: anytype, arena: Allocator, key: @TypeOf(self.*).Key) !?@TypeOf(self.*).Entity {
    const found = try read(self, arena, @TypeOf(self.*).sql.select_by_key, &key);
    return if (found.len == 0) null else found[0];
}

pub fn exists(self: anytype, key: @TypeOf(self.*).Key) !bool {
    const cursor = try self.executor.query(@TypeOf(self.*).sql.exists_by_key, &key);
    defer cursor.finish();
    var cell: [1]types.Cell = undefined;
    return cursor.next(&cell);
}

pub fn count(self: anytype) !u64 {
    const cursor = try self.executor.query(@TypeOf(self.*).sql.count, &.{});
    defer cursor.finish();
    var cell: [1]types.Cell = undefined;
    if (!try cursor.next(&cell)) return 0;
    return std.fmt.parseInt(u64, cell[0] orelse "0", 10);
}

pub fn insert(self: anytype, arena: Allocator, entity: @TypeOf(self.*).Entity) !void {
    try self.executor.exec(@TypeOf(self.*).sql.insert, &try values(@TypeOf(self.*), arena, entity));
}

/// Writes the columns that are neither of the key nor immutable, of the row of the key.
pub fn update(self: anytype, arena: Allocator, entity: @TypeOf(self.*).Entity) !void {
    const sql = @TypeOf(self.*).sql;
    if (sql.updatable_index.len == 0) @compileError("the table has nothing to update");
    const written = try values(@TypeOf(self.*), arena, entity);
    var params: [sql.updatable_index.len + sql.key_index.len]types.Param = undefined;
    inline for (sql.updatable_index, 0..) |column, i| params[i] = written[column];
    inline for (sql.key_index, 0..) |column, i| params[sql.updatable_index.len + i] = written[column];
    try self.executor.exec(sql.update, &params);
}

/// Inserts, or updates the row of the same key (`on conflict`).
pub fn save(self: anytype, arena: Allocator, entity: @TypeOf(self.*).Entity) !void {
    try self.executor.exec(@TypeOf(self.*).sql.upsert, &try values(@TypeOf(self.*), arena, entity));
}

pub fn deleteById(self: anytype, key: @TypeOf(self.*).Key) !void {
    try self.executor.exec(@TypeOf(self.*).sql.delete, &key);
}

fn read(self: anytype, arena: Allocator, query: []const u8, params: []const types.Param) ![]const @TypeOf(self.*).Entity {
    const Repo = @TypeOf(self.*);
    const cursor = try self.executor.query(query, params);
    defer cursor.finish();
    var rows: std.ArrayList(Repo.Entity) = .empty;
    var cells: Repo.Cells = undefined;
    while (try cursor.next(&cells)) try rows.append(arena, try Repo.Map.map(arena, cells));
    return rows.items;
}

fn values(comptime Repo: type, arena: Allocator, entity: Repo.Entity) !Repo.Values {
    if (!@hasDecl(Repo.Map, "values")) @compileError("this repository only reads: its Mapping has no `values`");
    return Repo.Map.values(arena, entity);
}
