//! Build module: fails when the tests take less of the branches of the application than `coverage` of `build.conf`,
//! a percentage. Run as `coverage <build.conf> <source directory> <branches.tsv> <hits> <tests> <shards>`: runs
//! `<tests>`, built from the sources `coverage_instrument.zig` rewrote, in `<shards>` processes at once (`--shard=k/n`
//! of `build/test_runner.zig`), with `DRACMA_COVERAGE=<hits>`, where `coverage_probe.zig` of each appends the branches
//! taken, and compares them with the ones of `<branches.tsv>`.
//! A decision known at compile time (`if (builtin.is_test)`, a `switch` on a type) is not counted.
const std = @import("std");

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const io = init.io;
    const args = try init.minimal.args.toSlice(arena);
    if (args.len != 7) std.process.fatal("usage: {s} <build.conf> <source directory> <branches.tsv> <hits> <tests> <shards>", .{args[0]});

    const conf = @import("build/tools/conf.zig");
    const settings = try conf.load(io, arena, args[1], args[2]);
    const minimum = settings.number("coverage");
    if (minimum > 100) std.process.fatal("{s}: 'coverage': {d} is not a percentage", .{ settings.file("coverage"), minimum });

    const shards = std.fmt.parseUnsigned(u32, args[6], 10) catch std.process.fatal("<shards>: {s}", .{args[6]});
    try runTests(init, args[4], args[5], @max(shards, 1));
    const cwd = std.Io.Dir.cwd();
    const branches = try parseBranches(arena, try cwd.readFileAlloc(io, args[3], arena, .unlimited));
    const hits = try parseHits(arena, try cwd.readFileAlloc(io, args[4], arena, .unlimited));
    const total = measure(branches, hits);
    if (meets(total, minimum)) return;

    try printFiles(arena, args[2], branches, hits);
    std.debug.print("error: the tests take {d}.{d}% of the {d} branches ({d}); the minimum is {d}%, `coverage` of {s}\n", .{
        total.percent() / 10, total.percent() % 10, total.counted, total.taken, minimum, settings.file("coverage"),
    });
    std.process.exit(1);
}

/// Runs `tests` in `shards` processes at once, writing the branches taken to `hits`, emptied first: each appends whole
/// lines, so they share it. Failed tests fail the check.
fn runTests(init: std.process.Init, hits: []const u8, tests: []const u8, shards: u32) !void {
    const io = init.io;
    const arena = init.arena.allocator();
    const file = try std.Io.Dir.cwd().createFile(io, hits, .{});
    file.close(io);

    var environ = try init.environ_map.clone(arena);
    // The progress pipe of the build is this check's, not the tests'.
    _ = environ.swapRemove("ZIG_PROGRESS");
    try environ.put("DRACMA_COVERAGE", hits);
    const children = try arena.alloc(std.process.Child, shards);
    for (children, 0..) |*child, shard| {
        // Quiet: the failures are the `test` step's to show.
        child.* = try std.process.spawn(io, .{
            .argv = &.{ tests, try std.fmt.allocPrint(arena, "--shard={d}/{d}", .{ shard, shards }) },
            .environ_map = &environ,
            .stdin = .ignore,
            .stdout = .ignore,
            .stderr = .ignore,
        });
    }
    var failure: ?std.process.Child.Term = null;
    for (children) |*child| {
        const term = try child.wait(io);
        if (!term.success()) failure = term;
    }
    if (failure) |term| std.process.fatal("the tests failed ({any}): `zig build test` shows why; coverage is not measured", .{term});
}

/// A line of `branches.tsv`; `decision` is the id shared by the branches of one `if`, `switch` or the like.
pub const Branch = struct { id: u32, decision: u32, path: []const u8, line: u32, kind: []const u8 };

/// The lines `<id> <decision> <file> <line> <kind>` of `branches.tsv`.
pub fn parseBranches(arena: std.mem.Allocator, text: []const u8) ![]const Branch {
    var result: std.ArrayList(Branch) = .empty;
    var lines = std.mem.tokenizeScalar(u8, text, '\n');
    while (lines.next()) |line| {
        var fields = std.mem.splitScalar(u8, line, '\t');
        try result.append(arena, .{
            .id = try std.fmt.parseInt(u32, fields.first(), 10),
            .decision = try std.fmt.parseInt(u32, fields.next() orelse return error.Malformed, 10),
            .path = fields.next() orelse return error.Malformed,
            .line = try std.fmt.parseInt(u32, fields.next() orelse return error.Malformed, 10),
            .kind = fields.next() orelse return error.Malformed,
        });
    }
    return result.items;
}

/// The ids written by the probe: `taken` the branches, `known` the decisions known at compile time.
pub const Hits = struct {
    taken: std.AutoHashMapUnmanaged(u32, void) = .empty,
    known: std.AutoHashMapUnmanaged(u32, void) = .empty,
};

pub fn parseHits(arena: std.mem.Allocator, text: []const u8) !Hits {
    var result: Hits = .{};
    var lines = std.mem.tokenizeScalar(u8, text, '\n');
    while (lines.next()) |line| {
        if (line[0] == 'x') {
            try result.known.put(arena, try std.fmt.parseInt(u32, line[1..], 10), {});
        } else {
            try result.taken.put(arena, try std.fmt.parseInt(u32, line, 10), {});
        }
    }
    return result;
}

/// The branches that count, without the decisions known at compile time, and how many of them the tests took.
pub const Total = struct {
    counted: u32 = 0,
    taken: u32 = 0,

    /// In tenths of a percent, rounded down; no branches is all of them.
    pub fn percent(total: Total) u32 {
        if (total.counted == 0) return 1000;
        return @intCast(@as(u64, total.taken) * 1000 / total.counted);
    }
};

pub fn measure(branches: []const Branch, hits: Hits) Total {
    var total: Total = .{};
    for (branches) |branch| {
        if (hits.known.contains(branch.decision)) continue;
        total.counted += 1;
        if (hits.taken.contains(branch.id)) total.taken += 1;
    }
    return total;
}

pub fn meets(total: Total, minimum: u32) bool {
    return @as(u64, total.taken) * 100 >= @as(u64, minimum) * total.counted;
}

/// One line for each file with a branch not taken: its share and the lines of those branches.
fn printFiles(arena: std.mem.Allocator, root: []const u8, branches: []const Branch, hits: Hits) !void {
    var start: usize = 0;
    while (start < branches.len) {
        var end = start;
        while (end < branches.len and std.mem.eql(u8, branches[end].path, branches[start].path)) end += 1;
        try printFile(arena, root, branches[start..end], hits);
        start = end;
    }
}

fn printFile(arena: std.mem.Allocator, root: []const u8, branches: []const Branch, hits: Hits) !void {
    const total = measure(branches, hits);
    if (total.taken == total.counted) return;
    var missed: std.Io.Writer.Allocating = .init(arena);
    for (branches) |branch| {
        if (hits.known.contains(branch.decision) or hits.taken.contains(branch.id)) continue;
        try missed.writer.print(" {d} ({s})", .{ branch.line, branch.kind });
    }
    std.debug.print("{s}/{s}: {d}.{d}% of {d} branches; not taken, by line:{s}\n", .{
        root, branches[0].path, total.percent() / 10, total.percent() % 10, total.counted, missed.written(),
    });
}

test "counts the branches taken, out of the decisions known at compile time" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const branches = try parseBranches(arena.allocator(), "0\t0\ta.zig\t2\tif true\n1\t0\ta.zig\t2\tif false\n" ++
        "2\t2\ta.zig\t5\twhile true\n3\t2\ta.zig\t5\twhile false\n5\t4\tb.zig\t1\tswitch prong\n");
    try std.testing.expectEqual(5, branches.len);
    try std.testing.expectEqualStrings("while false", branches[3].kind);
    const hits = try parseHits(arena.allocator(), "0\n5\nx2\n3\n");
    const total = measure(branches, hits);
    try std.testing.expectEqual(Total{ .counted = 3, .taken = 2 }, total);
    try std.testing.expectEqual(666, total.percent());
    try std.testing.expect(meets(total, 66));
    try std.testing.expect(!meets(total, 67));
    try std.testing.expect(meets(.{}, 100));
}
