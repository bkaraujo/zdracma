//! Test runner of the projects: the one of the Zig library (`lib/compiler/test_runner.zig`, without fuzzing), that
//! runs only a share of the tests when given `--shard=<k>/<n>`, so `n` processes of one binary run them in parallel.
//! A share is made of whole files: the tests of a file run in order, in one process, as they did before.
const builtin = @import("builtin");
const std = @import("std");
const testing = std.testing;

/// What the tests log goes to `log`, which counts the errors.
pub const std_options: std.Options = .{ .logFn = log };

/// `builtin.test_functions`, known only at run time.
var tests: []const std.builtin.TestFn = &.{};

/// Errors logged by the test that runs; `runTest` starts it over for each one.
var log_err_count: usize = 0;
/// The memory of the command line arguments, read once by `main` and never freed.
var fba_buffer: [8192]u8 = undefined;
var fba: std.heap.FixedBufferAllocator = .init(&fba_buffer);
/// The streams of the protocol with the build runner and their buffers, set up by `mainServer` (`--listen=-`) only.
var stdin_buffer: [4096]u8 = undefined;
var stdout_buffer: [4096]u8 = undefined;
var stdin_reader: std.Io.File.Reader = undefined;
var stdout_writer: std.Io.File.Writer = undefined;
/// The `Io` of those streams; the tests have their own, `testing.io_instance`.
const runner_io: std.Io = std.Io.Threaded.global_single_threaded.io();

/// The indexes, in `tests`, of the tests of this share.
var selected: []const u32 = &.{};

/// The share `index` of `count` that this process runs; by default, all the tests.
const Shard = struct { index: u32 = 0, count: u32 = 1 };

pub fn main(init: std.process.Init.Minimal) void {
    @disableInstrumentation();
    tests = builtin.test_functions;
    const args = init.args.toSlice(fba.allocator()) catch |err| std.debug.panic("command line: {t}", .{err});
    var listen = false;
    var shard: Shard = .{};
    for (args[1..]) |arg| {
        if (std.mem.eql(u8, arg, "--listen=-")) {
            listen = true;
        } else if (std.mem.startsWith(u8, arg, "--seed=")) {
            testing.random_seed = std.fmt.parseUnsigned(u32, arg["--seed=".len..], 0) catch @panic("--seed");
        } else if (std.mem.startsWith(u8, arg, "--shard=")) {
            shard = parseShard(arg["--shard=".len..]) orelse std.debug.panic("--shard=<k>/<n>, k < n: {s}", .{arg});
        } else if (!std.mem.startsWith(u8, arg, "--cache-dir=")) {
            std.debug.panic("unrecognized command line argument: {s}", .{arg});
        }
    }
    selected = select(shard);
    if (listen) {
        mainServer(init) catch |err| std.debug.panic("internal test runner failure: {t}", .{err});
    } else {
        mainTerminal(init);
    }
}

fn parseShard(text: []const u8) ?Shard {
    const slash = std.mem.indexOfScalar(u8, text, '/') orelse return null;
    const index = std.fmt.parseUnsigned(u32, text[0..slash], 10) catch return null;
    const count = std.fmt.parseUnsigned(u32, text[slash + 1 ..], 10) catch return null;
    if (count == 0 or index >= count) return null;
    return .{ .index = index, .count = count };
}

/// The tests of the files `shard.index`, `shard.index + shard.count`, ...: the files in the order of `tests`, where
/// the tests of one file are together, so files next to each other, often alike in their cost, go to different shares.
fn select(shard: Shard) []const u32 {
    const result = std.heap.page_allocator.alloc(u32, tests.len) catch @panic("OOM");
    var count: usize = 0;
    var file: u32 = 0;
    for (tests, 0..) |test_fn, i| {
        if (i > 0 and !std.mem.eql(u8, fileOf(tests[i - 1].name), fileOf(test_fn.name))) file += 1;
        if (file % shard.count != shard.index) continue;
        result[count] = @intCast(i);
        count += 1;
    }
    return result[0..count];
}

/// `infrastructure.ui.chart_screen_test` of `infrastructure.ui.chart_screen_test.test.a new account`.
fn fileOf(name: []const u8) []const u8 {
    const end = std.mem.indexOf(u8, name, ".test.") orelse return name;
    return name[0..end];
}

fn mainServer(init: std.process.Init.Minimal) !void {
    @disableInstrumentation();
    stdin_reader = .initStreaming(.stdin(), runner_io, &stdin_buffer);
    stdout_writer = .initStreaming(.stdout(), runner_io, &stdout_buffer);
    var server: std.zig.Server = .{ .in = &stdin_reader.interface, .out = &stdout_writer.interface };
    try server.serveStringMessage(.zig_version, builtin.zig_version_string);
    while (true) {
        const header = try server.receiveMessage();
        switch (header.tag) {
            .exit => return std.process.exit(0),
            .query_test_metadata => try serveMetadata(&server),
            .run_test => try runOne(init, &server),
            else => {
                std.debug.print("unsupported message: {x}\n", .{@backingInt(header.tag)});
                std.process.exit(1);
            },
        }
    }
}

/// The names of the tests of the share: the build runner then asks for each by its place in this list.
fn serveMetadata(server: *std.zig.Server) !void {
    var sa: std.heap.SafeAllocator = .init(std.heap.page_allocator, .{});
    defer if (sa.deinit() != 0) @panic("internal test runner memory leak");
    const gpa = sa.allocator();
    var string_bytes: std.ArrayList(u8) = .empty;
    defer string_bytes.deinit(gpa);
    try string_bytes.append(gpa, 0);
    const names = try gpa.alloc(u32, selected.len);
    defer gpa.free(names);
    const expected_panic_msgs = try gpa.alloc(u32, selected.len);
    defer gpa.free(expected_panic_msgs);
    for (selected, names, expected_panic_msgs) |index, *name, *expected_panic_msg| {
        name.* = @intCast(string_bytes.items.len);
        try string_bytes.appendSlice(gpa, tests[index].name);
        try string_bytes.append(gpa, 0);
        expected_panic_msg.* = 0;
    }
    try server.serveTestMetadata(.{
        .names = names,
        .expected_panic_msgs = expected_panic_msgs,
        .string_bytes = string_bytes.items,
    });
}

fn runOne(init: std.process.Init.Minimal, server: *std.zig.Server) !void {
    const place = try server.receiveBody_u32();
    try server.serveStringMessage(.test_started, &.{});
    const outcome = runTest(init, tests[selected[place]]);
    const Flags = std.zig.Server.Message.TestResults.Flags;
    try server.serveTestResults(.{ .index = place, .flags = .{
        .status = switch (outcome.status) {
            .pass => .pass,
            .skip => .skip,
            .fail => .fail,
        },
        .fuzz = false,
        .log_err_count = std.math.lossyCast(@FieldType(Flags, "log_err_count"), log_err_count),
        .leak_count = std.math.lossyCast(@FieldType(Flags, "leak_count"), outcome.leaks),
    } });
}

/// How a test ended; `err` is set only when it failed, and `leaks` is what its allocator found not freed.
const Outcome = struct { status: enum { pass, skip, fail }, err: ?anyerror = null, leaks: usize = 0 };

/// One test with its own allocator and `Io`, as the library's runner gives them.
fn runTest(init: std.process.Init.Minimal, test_fn: std.builtin.TestFn) Outcome {
    testing.environ = init.environ;
    testing.log_level = .warn;
    testing.allocator_instance = .init(std.heap.page_allocator, .{ .canary = 0xc3a701ba, .check_write_after_free = true });
    testing.io_instance = .init(testing.allocator, .{ .argv0 = .init(init.args), .environ = init.environ });
    log_err_count = 0;
    var outcome: Outcome = if (test_fn.func()) |_| .{ .status = .pass } else |err| switch (err) {
        error.SkipZigTest => .{ .status = .skip },
        else => failed: {
            if (@errorReturnTrace()) |trace| std.debug.dumpErrorReturnTrace(trace);
            break :failed .{ .status = .fail, .err = err };
        },
    };
    testing.io_instance.deinit();
    outcome.leaks = testing.allocator_instance.deinit();
    return outcome;
}

fn mainTerminal(init: std.process.Init.Minimal) void {
    @disableInstrumentation();
    var passed: usize = 0;
    var skipped: usize = 0;
    var failed: usize = 0;
    var leaks: usize = 0;
    var logged: usize = 0;
    for (selected, 1..) |index, place| {
        const test_fn = tests[index];
        std.debug.print("{d}/{d} {s}...", .{ place, selected.len, test_fn.name });
        const outcome = runTest(init, test_fn);
        logged += log_err_count;
        if (outcome.leaks != 0) leaks += 1;
        switch (outcome.status) {
            .pass => {
                passed += 1;
                std.debug.print("OK\n", .{});
            },
            .skip => {
                skipped += 1;
                std.debug.print("SKIP\n", .{});
            },
            .fail => {
                failed += 1;
                std.debug.print("FAIL ({t})\n", .{outcome.err.?});
            },
        }
    }
    std.debug.print("{d} passed; {d} skipped; {d} failed.\n", .{ passed, skipped, failed });
    if (logged != 0) std.debug.print("{d} errors were logged.\n", .{logged});
    if (leaks != 0) std.debug.print("{d} tests leaked memory.\n", .{leaks});
    if (leaks != 0 or logged != 0 or failed != 0) std.process.exit(1);
}

pub fn log(
    comptime level: std.log.Level,
    comptime scope: @EnumLiteral(),
    comptime format: []const u8,
    args: anytype,
) void {
    @disableInstrumentation();
    if (@backingInt(level) <= @backingInt(std.log.Level.err)) log_err_count +|= 1;
    if (@backingInt(level) <= @backingInt(testing.log_level)) {
        std.debug.print("[" ++ @tagName(scope) ++ "] (" ++ @tagName(level) ++ "): " ++ format ++ "\n", args);
    }
}
