//! The real documents of `docs/sensivel`, which never go to git, read on the machine that has them: each must be read, by
//! the layout of the bank of its folder, and its lines must add up to what it declares. A layout a bank changed fails
//! here and not in the invented fixtures. Not in `all.zig`: private files must not count for coverage, and CI has none.
//! `DRACMA_PDF_PASSWORDS` (apart by commas) opens the locked ones; without it they are only counted. A document kept in a
//! `legado` folder, anywhere under the root, is in a layout no longer supported: it is skipped.
const std = @import("std");
const Allocator = std.mem.Allocator;
const gpa = std.testing.allocator;
const io = std.testing.io;

const reader = @import("infrastructure/importing.zig").reader;

const Outcome = @import("domain/shared.zig").refusal.Outcome(@import("domain/importing.zig").document.Document);

const root = "docs/sensivel";
const passwords_key = "DRACMA_PDF_PASSWORDS";

const legacy = "legado";

const Tally = struct { read: usize = 0, locked: usize = 0, failed: usize = 0, skipped: usize = 0 };

/// Whether `path` is inside a `legado` folder.
fn legacyPath(path: []const u8) bool {
    var parts = std.mem.splitScalar(u8, std.fs.path.dirname(path) orelse "", '/');
    while (parts.next()) |part| if (std.mem.eql(u8, part, legacy)) return true;
    return false;
}

/// Each password is tried in a copy: the reader wipes the one it is given.
fn open(a: Allocator, bytes: []const u8, passwords: []const u8) Allocator.Error!Outcome {
    var result = try reader.read(a, bytes, null);
    var candidates = std.mem.tokenizeScalar(u8, passwords, ',');
    while (result == .refused and std.mem.eql(u8, result.refused.key, "import.password")) {
        const password = candidates.next() orelse break;
        result = try reader.read(a, bytes, try a.dupe(u8, password));
    }
    return result;
}

/// The path only and what is wrong: nothing of what the document says.
fn check(tally: *Tally, a: Allocator, path: []const u8, bytes: []const u8, passwords: []const u8) !void {
    const document = switch (try open(a, bytes, passwords)) {
        .done => |found| found,
        .refused => |refusal| {
            if (std.mem.eql(u8, refusal.key, "import.password")) {
                tally.locked += 1;
            } else fail(tally, path, refusal.key);
            return;
        },
    };
    tally.read += 1;
    var parts = std.mem.splitScalar(u8, path, '/');
    _ = parts.next();
    const bank = parts.next() orelse "";
    if (!std.mem.eql(u8, bank, @tagName(document.issuer))) fail(tally, path, "read as of another bank");
    if (!document.declared.eql(document.total())) fail(tally, path, "the lines do not add up to the declared total");
}

fn fail(tally: *Tally, path: []const u8, why: []const u8) void {
    tally.failed += 1;
    std.debug.print("{s}/{s}: {s}\n", .{ root, path, why });
}

test "reads the real documents of the machine" {
    const dir = std.Io.Dir.cwd().openDir(io, root, .{ .iterate = true }) catch |err| switch (err) {
        error.FileNotFound => return error.SkipZigTest,
        else => return err,
    };
    defer dir.close(io);
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const passwords = std.testing.environ.getAlloc(arena.allocator(), passwords_key) catch |err| switch (err) {
        error.EnvironmentVariableMissing => "",
        else => return err,
    };
    var walker = try dir.walk(gpa);
    defer walker.deinit();
    var tally: Tally = .{};
    var one: std.heap.ArenaAllocator = .init(gpa);
    defer one.deinit();
    while (try walker.next(io)) |entry| {
        if (entry.kind != .file) continue;
        if (legacyPath(entry.path)) {
            tally.skipped += 1;
            continue;
        }
        _ = one.reset(.retain_capacity);
        const a = one.allocator();
        const bytes = try entry.dir.readFileAlloc(io, entry.basename, a, .limited(reader.size_max));
        try check(&tally, a, entry.path, bytes, passwords);
    }
    if (tally.skipped > 0) std.debug.print("{d} real documents in {s} folders, not checked\n", .{ tally.skipped, legacy });
    if (tally.locked > 0) std.debug.print("{d} real documents locked, not checked: set {s}\n", .{ tally.locked, passwords_key });
    try std.testing.expectEqual(0, tally.failed);
}
