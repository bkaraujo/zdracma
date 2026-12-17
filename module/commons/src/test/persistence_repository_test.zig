const std = @import("std");
const equal = std.testing.expectEqual;
const equalText = std.testing.expectEqualStrings;

const executors = @import("persistence/repository/executor.zig");
const Param = executors.Param;
const repositories = @import("persistence/repository/repository.zig");
const sqls = @import("persistence/repository/sql.zig");

const Note = struct { id: []const u8, text: []const u8, created: []const u8 };

const Notes = struct {
    pub const table: sqls.Table = .{
        .name = "note",
        .columns = &.{ "id", "txt_text", "tms_created" },
        .primary_keys = &.{"id"},
        .immutable = &.{"tms_created"},
    };

    pub fn map(arena: std.mem.Allocator, cells: [3]executors.Cell) !Note {
        return .{ .id = try arena.dupe(u8, cells[0].?), .text = try arena.dupe(u8, cells[1].?), .created = try arena.dupe(u8, cells[2].?) };
    }

    pub fn values(_: std.mem.Allocator, note: Note) ![3]Param {
        return .{ note.id, note.text, note.created };
    }
};

const Reads = struct {
    pub const table: sqls.Table = .{ .schema = "app", .name = "tag", .columns = &.{"id"}, .primary_keys = &.{"id"} };

    pub fn map(arena: std.mem.Allocator, cells: [1]executors.Cell) ![]const u8 {
        return arena.dupe(u8, cells[0].?);
    }
};

/// An executor in memory: answers the rows it was given and remembers the last statement.
const Memory = struct {
    rows: []const [3]executors.Cell = &.{},
    at: usize = 0,
    sql: []const u8 = "",
    params: [4]Param = @splat(null),
    finished: u32 = 0,
    fail: bool = false,

    fn executor(self: *Memory) executors.Executor {
        return .{ .context = self, .query_fn = query, .exec_fn = exec };
    }

    fn remember(self: *Memory, sql: []const u8, params: []const Param) !void {
        if (self.fail) return error.Down;
        self.sql = sql;
        @memcpy(self.params[0..params.len], params);
    }

    fn query(context: *anyopaque, sql: []const u8, params: []const Param) anyerror!executors.Cursor {
        const self: *Memory = @ptrCast(@alignCast(context));
        try self.remember(sql, params);
        self.at = 0;
        return .{ .context = self, .next_fn = next, .finish_fn = finish };
    }

    fn exec(context: *anyopaque, sql: []const u8, params: []const Param) anyerror!void {
        const self: *Memory = @ptrCast(@alignCast(context));
        try self.remember(sql, params);
    }

    fn next(context: *anyopaque, cells: []executors.Cell) anyerror!bool {
        const self: *Memory = @ptrCast(@alignCast(context));
        if (self.at == self.rows.len) return false;
        @memcpy(cells, self.rows[self.at][0..cells.len]);
        self.at += 1;
        return true;
    }

    fn finish(context: *anyopaque) void {
        const self: *Memory = @ptrCast(@alignCast(context));
        self.finished += 1;
    }
};

const Repo = repositories.Repository(Note, Notes);

test "the statements come from the description of the table" {
    const sql = sqls.Sql(Notes.table);
    try equalText("select id, txt_text, tms_created from note", sql.select_all);
    try equalText("select id, txt_text, tms_created from note where id = $1", sql.select_by_key);
    try equalText("select id, txt_text, tms_created from note where txt_text = $1 order by id", sql.selectWhere("txt_text = $1 order by id"));
    try equalText("select 1 from note where id = $1", sql.exists_by_key);
    try equalText("select count(*) from note", sql.count);
    try equalText("insert into note (id, txt_text, tms_created) values ($1, $2, $3)", sql.insert);
    try equalText("update note set txt_text = $1 where id = $2", sql.update);
    try equalText(sql.insert ++ " on conflict (id) do update set txt_text = excluded.txt_text", sql.upsert);
    try equalText("delete from note where id = $1", sql.delete);
}

test "a schema qualifies the table, and a table with only its key has nothing to update on a conflict" {
    const sql = sqls.Sql(Reads.table);
    try equalText("select id from app.tag", sql.select_all);
    try equalText("insert into app.tag (id) values ($1) on conflict (id) do nothing", sql.upsert);
}

test "a composite key is a condition on each column" {
    const sql = sqls.Sql(.{ .name = "split", .columns = &.{ "a", "b", "c" }, .primary_keys = &.{ "a", "b" } });
    try equalText("delete from split where a = $1 and b = $2", sql.delete);
    try equalText("update split set c = $1 where a = $2 and b = $3", sql.update);
}

test "reads the rows into entities and asks for what the key says" {
    var memory: Memory = .{ .rows = &.{ .{ "1", "a", "t" }, .{ "2", "b", "u" } } };
    const repo: Repo = .{ .executor = memory.executor() };
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const all = try repo.findAll(arena.allocator());
    try equal(@as(usize, 2), all.len);
    try equalText("b", all[1].text);
    try equalText("select id, txt_text, tms_created from note", memory.sql);

    const found = try repo.findById(arena.allocator(), .{"2"});
    try equalText("1", found.?.id);
    try equalText("2", memory.params[0].?);

    const where = try repo.findWhere(arena.allocator(), "txt_text = $1", &.{"a"});
    try equal(@as(usize, 2), where.len);
    try equalText("select id, txt_text, tms_created from note where txt_text = $1", memory.sql);
    try equal(@as(u32, 3), memory.finished);

    memory.rows = &.{};
    try std.testing.expect(try repo.findById(arena.allocator(), .{"9"}) == null);
}

test "asks whether a key exists and how many rows there are" {
    var memory: Memory = .{ .rows = &.{.{ "3", null, null }} };
    const repo: Repo = .{ .executor = memory.executor() };

    try std.testing.expect(try repo.exists(.{"3"}));
    try equal(@as(u64, 3), try repo.count());
    memory.rows = &.{};
    try std.testing.expect(!try repo.exists(.{"3"}));
    try equal(@as(u64, 0), try repo.count());
    memory.rows = &.{.{ null, null, null }};
    try equal(@as(u64, 0), try repo.count());
}

test "writes by the columns of the description, an update only the updatable ones" {
    var memory: Memory = .{};
    const repo: Repo = .{ .executor = memory.executor() };
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const note: Note = .{ .id = "7", .text = "x", .created = "t" };

    try repo.insert(arena.allocator(), note);
    try equalText("x", memory.params[1].?);
    try equalText("t", memory.params[2].?);
    try repo.update(arena.allocator(), note);
    try equalText("update note set txt_text = $1 where id = $2", memory.sql);
    try equalText("x", memory.params[0].?);
    try equalText("7", memory.params[1].?);
    try repo.save(arena.allocator(), note);
    try std.testing.expect(std.mem.indexOf(u8, memory.sql, "on conflict") != null);
    try repo.deleteById(.{"7"});
    try equalText("delete from note where id = $1", memory.sql);
    try equalText("7", memory.params[0].?);
}

test "a failure of the executor is the failure of the repository" {
    var memory: Memory = .{ .fail = true };
    const repo: Repo = .{ .executor = memory.executor() };
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    try std.testing.expectError(error.Down, repo.findAll(arena.allocator()));
    try std.testing.expectError(error.Down, repo.exists(.{"1"}));
    try std.testing.expectError(error.Down, repo.deleteById(.{"1"}));
}

test "a repository without values only reads" {
    var memory: Memory = .{ .rows = &.{.{ "a", null, null }} };
    const repo = repositories.Repository([]const u8, Reads){ .executor = memory.executor() };
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try equalText("a", (try repo.findAll(arena.allocator()))[0]);
}
