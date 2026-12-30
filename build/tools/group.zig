//! What a group of rules shares: the files of the directories, read once and parsed at most once, and the `main`
//! that runs each rule of the group over every one of them.
//! A rule is a file of `build/rules` with `Context`, `read(arena, settings) !Context` and `check(unit, context) !usize`:
//! `check` prints its errors and returns how many; any of them fails the group. A rule that also looks at the
//! directories of the build itself says `pub const reads_build = true;`. One that compares files with each other declares
//! `finish(context) !usize`, run after the last file of each directory.
const std = @import("std");

const conf = @import("build/tools/conf.zig");
const flow = @import("build/tools/flow.zig");
const source = @import("build/tools/source.zig");

/// A `.zig` file of a directory. Its syntax tree and its control flow are made the first time a rule asks for them.
pub const Unit = struct {
    arena: std.mem.Allocator,
    io: std.Io,
    root: []const u8,
    path: []const u8,
    text: [:0]const u8,
    /// The directory of Zig's `std`, for the groups that get it (`--std=<lib directory>`); else empty.
    std_dir: []const u8 = "",
    syntax: ?source.Parsed = null,
    control_flow: ?[]const flow.Control = null,

    pub fn parsed(self: *Unit) !source.Parsed {
        if (self.syntax) |syntax| return syntax;
        const syntax = try source.parse(self.arena, self.text);
        self.syntax = syntax;
        return syntax;
    }

    pub fn controls(self: *Unit) ![]const flow.Control {
        if (self.control_flow) |found| return found;
        const found = try flow.controls(self.arena, try self.parsed());
        self.control_flow = found;
        return found;
    }
};

/// The `read` of a rule whose parameter is the number set for `key`.
pub fn limit(comptime key: []const u8) fn (std.mem.Allocator, conf.Conf) anyerror!u32 {
    return struct {
        fn read(_: std.mem.Allocator, settings: conf.Conf) anyerror!u32 {
            return settings.number(key);
        }
    }.read;
}

/// The `main` of a group, run as `<name> [--std=<lib directory>] <build.conf> <directory>... [-- <build directory>...]`. Each rule reads its
/// parameters from the settings of each directory; the rules that `reads_build` also see the ones after `--`.
pub fn run(init: std.process.Init, comptime rules: []const type) !void {
    const arena = init.arena.allocator();
    const all = try init.minimal.args.toSlice(arena);
    const std_dir = if (all.len > 1) try stdDir(arena, all[1]) else null;
    const args = if (std_dir == null) all else all[1..];
    if (args.len < 3) std.process.fatal("usage: {s} <build.conf> <directory>... [-- <build directory>...]", .{args[0]});

    const split = for (args[2..], 2..) |arg, index| {
        if (std.mem.eql(u8, arg, "--")) break index;
    } else args.len;
    var failures: usize = 0;
    for (args[2..split]) |root| failures += try inRoot(init, .{ .general = args[1], .root = root, .std_dir = std_dir orelse "" }, rules);
    for (args[@min(split + 1, args.len)..]) |root| failures += try inRoot(init, .{ .general = args[1], .root = root, .build = true }, rules);
    if (failures != 0) std.process.exit(1);
}

/// `<lib>/std` of the argument `--std=<lib>`; any other argument has none.
fn stdDir(arena: std.mem.Allocator, arg: []const u8) !?[]const u8 {
    const prefix = "--std=";
    if (!std.mem.startsWith(u8, arg, prefix)) return null;
    return try std.fs.path.join(arena, &.{ arg[prefix.len..], "std" });
}

/// A directory to check and the settings for it: `general` is the path of `build.conf`, and `build` says that only the
/// rules that `reads_build` look at it.
const Root = struct { general: []const u8, root: []const u8, build: bool = false, std_dir: []const u8 = "" };

fn inRoot(init: std.process.Init, given: Root, comptime rules: []const type) !usize {
    const arena = init.arena.allocator();
    const settings = try conf.load(init.io, arena, given.general, given.root);
    const units = try read(init, given.root);
    for (units) |*unit| unit.std_dir = given.std_dir;
    var failures: usize = 0;
    inline for (rules) |rule| {
        if (!given.build or readsBuild(rule)) {
            const context = try rule.read(arena, settings);
            for (units) |*unit| failures += try rule.check(unit, context);
            if (@hasDecl(rule, "finish")) failures += try rule.finish(context);
        }
    }
    return failures;
}

fn readsBuild(comptime rule: type) bool {
    return @hasDecl(rule, "reads_build") and rule.reads_build;
}

/// The files of the directory `root`, or the only one when it is a file.
fn read(init: std.process.Init, root: []const u8) ![]Unit {
    const arena = init.arena.allocator();
    const io = init.io;
    if (std.mem.endsWith(u8, root, ".zig")) {
        const text = try std.Io.Dir.cwd().readFileAllocOptions(io, root, arena, .unlimited, .of(u8), 0);
        const parent = std.fs.path.dirname(root) orelse ".";
        const single = try arena.alloc(Unit, 1);
        single[0] = .{ .arena = arena, .io = io, .root = parent, .path = std.fs.path.basename(root), .text = text };
        return single;
    }
    const dir = try std.Io.Dir.cwd().openDir(io, root, .{ .iterate = true });
    defer dir.close(io);
    var walker = try dir.walk(arena);
    defer walker.deinit();

    var units: std.ArrayList(Unit) = .empty;
    while (try walker.next(io)) |item| {
        if (item.kind != .file or !std.mem.endsWith(u8, item.path, ".zig")) continue;
        const text = try dir.readFileAllocOptions(io, item.path, arena, .unlimited, .of(u8), 0);
        try units.append(arena, .{ .arena = arena, .io = io, .root = root, .path = try arena.dupe(u8, item.path), .text = text });
    }
    return units.items;
}

test "parses a file and its flow once, however many rules ask" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var unit: Unit = .{
        .arena = arena.allocator(),
        .io = std.testing.io,
        .root = "r",
        .path = "a.zig",
        .text = "fn f(a: bool) void { if (a) {} }",
    };
    const first = try unit.parsed();
    try std.testing.expectEqual(first.functions.ptr, (try unit.parsed()).functions.ptr);
    const controls = try unit.controls();
    try std.testing.expectEqual(1, controls.len);
    try std.testing.expectEqual(controls.ptr, (try unit.controls()).ptr);
}

test "takes the directory of std from its argument" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const found = try stdDir(arena.allocator(), "--std=lib") orelse return error.Missing;
    try std.testing.expectEqualStrings("lib" ++ std.fs.path.sep_str ++ "std", found);
    try std.testing.expectEqual(null, try stdDir(arena.allocator(), "build.conf"));
}

test "reads the number of a key" {
    const settings: conf.Conf = .{ .general = "g", .general_text = "a = 7\n" };
    try std.testing.expectEqual(7, try limit("a")(std.testing.allocator, settings));
}
