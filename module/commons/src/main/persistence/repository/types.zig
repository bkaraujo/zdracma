//! The types of `persistence/repository`. The functions are in the other files of the directory; a type names the ones that
//! are its methods. Only what depends on the parameters of a generic type is written here.
/// A text parameter; null is SQL `NULL`.
pub const Param = @import("persistence/driver/types.zig").Param;
const executors = @import("persistence/repository/executor.zig");

/// The text of a column of a row; null is SQL `NULL`.
pub const Cell = ?[]const u8;

/// The rows of the statement under way; `context` is the state of the adapter.
pub const Cursor = struct {
    context: *anyopaque,
    next_fn: *const fn (context: *anyopaque, cells: []Cell) anyerror!bool,
    finish_fn: *const fn (context: *anyopaque) void,

    pub const next = executors.next;
    pub const finish = executors.finish;
};

/// Driven port of the repositories: runs a statement of text parameters and walks the rows it answers, `query` for those
/// whose rows matter, `exec` for the others. One cursor at a time per executor; the cells of a row live until the next
/// call. `context` is the state of the adapter, which a provider gives.
pub const Executor = struct {
    context: *anyopaque,
    query_fn: *const fn (context: *anyopaque, sql: []const u8, params: []const Param) anyerror!Cursor,
    exec_fn: *const fn (context: *anyopaque, sql: []const u8, params: []const Param) anyerror!void,

    pub const query = executors.query;
    pub const exec = executors.exec;
};

/// What `Sql` needs to know of a table; without a `schema`, the statements name the table alone.
pub const Table = struct {
    schema: ?[]const u8 = null,
    name: []const u8,
    columns: []const []const u8,
    primary_keys: []const []const u8,
    /// Columns an update leaves as they are (`tms_created_at`, a reference that never changes).
    immutable: []const []const u8 = &.{},
};

/// The statements of `table`, made at compile time (`sql.zig`).
pub fn Sql(comptime table: Table) type {
    const sqls = @import("persistence/repository/sql.zig");
    return struct {
        /// `schema.table`, or `table` without a schema: the name every statement uses.
        pub const qualified = if (table.schema) |schema| schema ++ "." ++ table.name else table.name;
        pub const column_list = sqls.joined(table.columns, ", ");

        /// The columns an update writes: neither of the key nor immutable. Their places in `table.columns` are `updatable_index`.
        pub const updatable_index = sqls.places(table, false);
        pub const key_index = sqls.places(table, true);

        pub const select_all = "select " ++ column_list ++ " from " ++ qualified;
        pub const select_by_key = select_all ++ " where " ++ sqls.keyCondition(table, 0);
        pub const exists_by_key = "select 1 from " ++ qualified ++ " where " ++ sqls.keyCondition(table, 0);
        pub const count = "select count(*) from " ++ qualified;
        pub const insert = "insert into " ++ qualified ++ " (" ++ column_list ++ ") values (" ++ sqls.marks(table.columns.len) ++ ")";
        pub const update = "update " ++ qualified ++ " set " ++ sqls.assignments(table, false) ++ " where " ++
            sqls.keyCondition(table, updatable_index.len);
        pub const upsert = insert ++ " on conflict (" ++ sqls.joined(table.primary_keys, ", ") ++ ")" ++ sqls.conflict(table);
        pub const delete = "delete from " ++ qualified ++ " where " ++ sqls.keyCondition(table, 0);

        /// The select of every row that `tail` (a condition, an `order by`) bounds.
        pub fn selectWhere(comptime tail: []const u8) []const u8 {
            return select_all ++ " where " ++ tail;
        }
    };
}

/// The CRUD of the table of `Mapping` over the entity `T` (`repository.zig` says what a `Mapping` is).
pub fn Repository(comptime T: type, comptime Mapping: type) type {
    const table: Table = Mapping.table;

    const repositories = @import("persistence/repository/repository.zig");
    return struct {
        pub const Entity = T;
        pub const Map = Mapping;
        pub const sql = Sql(table);
        pub const Key = [table.primary_keys.len]Param;
        pub const Values = [table.columns.len]Param;
        pub const Cells = [table.columns.len]Cell;

        executor: Executor,

        pub const findAll = repositories.findAll;
        pub const findWhere = repositories.findWhere;
        pub const findById = repositories.findById;
        pub const exists = repositories.exists;
        pub const count = repositories.count;
        pub const insert = repositories.insert;
        pub const update = repositories.update;
        pub const save = repositories.save;
        pub const deleteById = repositories.deleteById;
    };
}
