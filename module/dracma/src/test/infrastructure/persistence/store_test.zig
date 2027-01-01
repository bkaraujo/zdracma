const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const gpa = std.testing.allocator;
const io = std.testing.io;

const events = @import("domain/replication.zig").event;
const journals = @import("infrastructure/persistence.zig").journal;
const snapshots = @import("infrastructure/persistence.zig").snapshot;
const writing = @import("infrastructure/persistence/journal/journal.zig");
const record = @import("infrastructure/persistence/record.zig");

const Id = [16]u8;

const ledger: Id = @splat(9);
const roots = [5]Id{ @splat(1), @splat(2), @splat(3), @splat(4), @splat(5) };

fn event(n: u8, payload: events.Payload) events.Event {
    return .{ .header = .{ .id = @splat(100 + n), .ledger = ledger, .device = @splat(7), .hlc = .{ .wall_ms = n } }, .payload = payload };
}

const created = event(1, .{ .ledger_created = .{ .roots = roots } });

fn account(n: u8, name: []const u8) events.Event {
    return event(n, .{ .account_created = .{ .id = @splat(n), .parent = roots[0], .name = name, .type = .asset } });
}

/// Three records of one byte, two and three.
fn three(out: *std.Io.Writer) !void {
    for ([_][]const u8{ "a", "bb", "ccc" }) |payload| try record.frame(out, payload);
}

test "reads the records up to the first cut short or damaged" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    var buffer: [64]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buffer);
    try three(&w);
    const bytes = w.buffered();
    try equal(@as(usize, 3), (try record.scan(a, bytes)).payloads.len);
    const third = 9 + 10;
    for (third + 1..bytes.len) |cut| {
        const found = try record.scan(a, bytes[0..cut]);
        try equal(@as(usize, 2), found.payloads.len);
        try equal(@as(usize, third), found.end);
    }
    bytes[17] ^= 1;
    try equal(@as(usize, 1), (try record.scan(a, bytes)).payloads.len);
    for ([_]u32{ 0, 2 << 20 }) |size| {
        std.mem.writeInt(u32, bytes[0..4], size, .little);
        try equal(@as(usize, 0), (try record.scan(a, bytes)).payloads.len);
    }
}

/// The state of a loaded ledger, to compare.
fn hash(loaded: *const snapshots.Loaded) !u64 {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var out: std.Io.Writer.Allocating = .init(arena.allocator());

    const states = @import("domain/replication.zig").snapshot;

    const codec = @import("infrastructure/persistence.zig").codec;
    for (try states.state(arena.allocator(), &loaded.replica.?)) |payload| try codec.encode(&out.writer, event(0, payload));
    return std.hash.Wyhash.hash(0, out.written());
}

fn append(loaded: *snapshots.Loaded, list: []const events.Event) !void {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    try loaded.journal.append(arena.allocator(), list);
}

test "recovers a journal cut in the middle of a write" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var loaded = try snapshots.load(gpa, io, tmp.dir, ledger);
    try expect(loaded.replica == null);
    try snapshots.compact(gpa, io, tmp.dir, &loaded);
    try append(&loaded, &.{ created, account(12, "Um") });
    const whole = loaded.journal.end;
    try append(&loaded, &.{account(13, "Dois")});
    try loaded.journal.file.setLength(io, loaded.journal.end - 3);
    loaded.deinit();
    var again = try snapshots.load(gpa, io, tmp.dir, ledger);
    try equal(whole, again.journal.end);
    try expect(again.discarded > 0);
    try expect(again.replica.?.ledger.chart.find(@splat(12)) != null);
    try expect(again.replica.?.ledger.chart.find(@splat(13)) == null);
    try append(&again, &.{account(14, "Três")});
    again.deinit();
    // What it was is beside it, whole.
    const copy = try tmp.dir.statFile(io, "journal.damaged.1.bin", .{});
    try equal(whole + again.discarded, copy.size);
    var last = try snapshots.load(gpa, io, tmp.dir, ledger);
    defer last.deinit();
    try equal(@as(u64, 0), last.discarded);
    try expect(last.replica.?.ledger.chart.find(@splat(14)) != null);
}

test "a journal damaged in the middle is kept whole beside what goes on, once for each damage" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    for (1..3) |time| {
        var loaded = try snapshots.load(gpa, io, tmp.dir, ledger);
        if (loaded.replica == null) try append(&loaded, &.{created});
        const at = loaded.journal.end;
        try append(&loaded, &.{account(@intCast(20 + time), "Um")});
        try append(&loaded, &.{account(@intCast(30 + time), "Dois")});
        // One byte of the first record; the second is whole after it.
        try loaded.journal.file.writePositionalAll(io, "\xff\xff", at + 10);
        const size = loaded.journal.end;
        loaded.deinit();
        var again = try snapshots.load(gpa, io, tmp.dir, ledger);
        defer again.deinit();
        try equal(at, again.journal.end);
        try equal(size - at, again.discarded);
        var name: [40]u8 = undefined;
        const copy = try tmp.dir.statFile(io, try std.fmt.bufPrint(&name, "journal.damaged.{d}.bin", .{time}), .{});
        try equal(size, copy.size);
    }
    // Where no copy can be kept nothing is cut.
    var loaded = try snapshots.load(gpa, io, tmp.dir, ledger);
    try append(&loaded, &.{account(40, "Um")});
    const size = loaded.journal.end;
    try loaded.journal.file.setLength(io, size - 1);
    loaded.deinit();
    writing.forced_failures = 1;
    try std.testing.expectError(error.InputOutput, snapshots.load(gpa, io, tmp.dir, ledger));
    try equal(size - 1, (try tmp.dir.statFile(io, journals.file_name, .{})).size);
    try std.testing.expectError(error.FileNotFound, tmp.dir.statFile(io, "journal.damaged.3.bin", .{}));
}

test "compacts without changing the state" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var loaded = try snapshots.load(gpa, io, tmp.dir, ledger);
    try append(&loaded, &.{ created, account(12, "Um"), account(13, "Dois") });
    const old = try tmp.dir.readFileAlloc(io, journals.file_name, gpa, .limited(1 << 20));
    defer gpa.free(old);
    loaded.deinit();
    var reloaded = try snapshots.load(gpa, io, tmp.dir, ledger);
    const before = try hash(&reloaded);
    try snapshots.compact(gpa, io, tmp.dir, &reloaded);
    try equal(@as(u64, journals.header_size), reloaded.journal.end);
    reloaded.deinit();
    var compacted = try snapshots.load(gpa, io, tmp.dir, ledger);
    try equal(before, try hash(&compacted));
    try append(&compacted, &.{account(14, "Três")});
    const after = compacted.journal.generation;
    compacted.deinit();
    var more = try snapshots.load(gpa, io, tmp.dir, ledger);
    try expect(more.replica.?.ledger.chart.find(@splat(14)) != null);
    more.deinit();
    // The power went between the snapshot and the new journal: the old one is left.
    try tmp.dir.writeFile(io, .{ .sub_path = journals.file_name, .data = old });
    var recovered = try snapshots.load(gpa, io, tmp.dir, ledger);
    defer recovered.deinit();
    try equal(before, try hash(&recovered));
    try equal(after, recovered.journal.generation);
}

fn fails(tmp: std.Io.Dir, name: []const u8, data: []const u8, expected: anyerror) !void {
    try tmp.writeFile(io, .{ .sub_path = name, .data = data });
    try std.testing.expectError(expected, snapshots.load(gpa, io, tmp, ledger));
}

fn damaged(dir: std.Io.Dir, name: []const u8, at: usize, expected: anyerror) !void {
    const bytes = try dir.readFileAlloc(io, name, gpa, .limited(1 << 20));
    defer gpa.free(bytes);
    bytes[at] ^= 0x55;
    try fails(dir, name, bytes, expected);
    bytes[at] ^= 0x55;
    try dir.writeFile(io, .{ .sub_path = name, .data = bytes });
}

test "refuses files of another version or ledger, and damaged ones" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var loaded = try snapshots.load(gpa, io, tmp.dir, ledger);
    try append(&loaded, &.{created});
    loaded.deinit();
    loaded = try snapshots.load(gpa, io, tmp.dir, ledger);
    try snapshots.compact(gpa, io, tmp.dir, &loaded);
    loaded.deinit();
    for ([_][]const u8{ journals.file_name, snapshots.file_name }) |name| {
        try damaged(tmp.dir, name, 0, error.Corrupt);
        try damaged(tmp.dir, name, 4, error.Version);
        try damaged(tmp.dir, name, 8, error.OtherLedger);
    }
    try damaged(tmp.dir, snapshots.file_name, 32, error.Corrupt);
    try damaged(tmp.dir, snapshots.file_name, 36, error.Corrupt);
    try fails(tmp.dir, snapshots.file_name, "DRS1", error.Corrupt);
    try tmp.dir.deleteFile(io, snapshots.file_name);
    try fails(tmp.dir, journals.file_name, "DRJ1", error.Corrupt);
    try tmp.dir.deleteFile(io, journals.file_name);
    try tmp.dir.createDirPath(io, journals.file_name);
    try std.testing.expectError(error.IsDir, snapshots.load(gpa, io, tmp.dir, ledger));
    try tmp.dir.createDirPath(io, snapshots.file_name);
    try std.testing.expectError(error.IsDir, snapshots.load(gpa, io, tmp.dir, ledger));
}

fn loads(allocator: std.mem.Allocator, journal: []const u8) !void {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = journals.file_name, .data = journal });
    var loaded = try snapshots.load(allocator, io, tmp.dir, ledger);
    {
        defer loaded.deinit();
        // The writer of memory says `WriteFailed` when out of it.
        snapshots.compact(allocator, io, tmp.dir, &loaded) catch |err| return if (err == error.WriteFailed) error.OutOfMemory else err;
    }
    var again = try snapshots.load(allocator, io, tmp.dir, ledger);
    again.deinit();
}

test "survives the lack of memory" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var loaded = try snapshots.load(gpa, io, tmp.dir, ledger);
    try append(&loaded, &.{ created, account(12, "Um") });
    loaded.deinit();
    const journal = try tmp.dir.readFileAlloc(io, journals.file_name, gpa, .limited(1 << 20));
    defer gpa.free(journal);
    try std.testing.checkAllAllocationFailures(gpa, loads, .{journal});
}

test "gives up on a record that is not an event" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var loaded = try snapshots.load(gpa, io, tmp.dir, ledger);
    try append(&loaded, &.{created});
    loaded.deinit();
    loaded = try snapshots.load(gpa, io, tmp.dir, ledger);
    try snapshots.compact(gpa, io, tmp.dir, &loaded);
    var buffer: [16]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buffer);
    try record.frame(&w, "no");
    try loaded.journal.file.writePositionalAll(io, w.buffered(), loaded.journal.end);
    loaded.deinit();
    try std.testing.expectError(error.UnknownVersion, snapshots.load(gpa, io, tmp.dir, ledger));
}

test "keeps the preferences of the device" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();

    const preferences = @import("infrastructure/persistence.zig").settings_file;
    var settings = try preferences.load(io, tmp.dir, a);
    try preferences.save(io, tmp.dir, &settings);
    settings.load(.DURATION_HIGHLIGHT, "9");
    try preferences.save(io, tmp.dir, &settings);
    const read = try preferences.load(io, tmp.dir, a);
    try equal(@as(?u8, 9), read.values.get(.DURATION_HIGHLIGHT));
    try tmp.dir.writeFile(io, .{ .sub_path = preferences.file_name, .data = "x\nOTHER=1\nDURATION_TOAST=8" });
    try equal(@as(?u8, 8), (try preferences.load(io, tmp.dir, a)).values.get(.DURATION_TOAST));
    try tmp.dir.deleteFile(io, preferences.file_name);
    try tmp.dir.createDirPath(io, preferences.file_name);
    try std.testing.expectError(error.IsDir, preferences.load(io, tmp.dir, a));
}

test "a second window is refused the ledger while the first has it, and what the first keeps is there" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var first = try snapshots.load(gpa, io, tmp.dir, ledger);
    try append(&first, &.{ created, account(12, "Um") });
    try std.testing.expectError(error.LedgerInUse, snapshots.load(gpa, io, tmp.dir, ledger));
    first.deinit();
    first = try snapshots.load(gpa, io, tmp.dir, ledger);
    // The journal starts again; the lock is the same.
    try snapshots.compact(gpa, io, tmp.dir, &first);
    try std.testing.expectError(error.LedgerInUse, snapshots.load(gpa, io, tmp.dir, ledger));
    first.deinit();
    var second = try snapshots.load(gpa, io, tmp.dir, ledger);
    defer second.deinit();
    try expect(second.replica.?.ledger.chart.find(@splat(12)) != null);

    var blocked = std.testing.tmpDir(.{});
    defer blocked.cleanup();
    try blocked.dir.createDirPath(io, journals.lock_name);
    try std.testing.expectError(error.IsDir, snapshots.load(gpa, io, blocked.dir, ledger));
}

test "a write refused by the disk is not in the journal when it opens again" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    defer writing.forced_failures = 0;
    var loaded = try snapshots.load(gpa, io, tmp.dir, ledger);
    try append(&loaded, &.{created});
    const end = loaded.journal.end;
    writing.forced_failures = 1;
    try std.testing.expectError(error.InputOutput, append(&loaded, &.{account(12, "Um")}));
    try equal(end, (try loaded.journal.file.stat(io)).size);
    try expect(!loaded.journal.torn);

    // Neither the write nor its cut got to the disk: the next write cuts first, and is refused while it can't.
    writing.forced_failures = 3;
    try std.testing.expectError(error.InputOutput, append(&loaded, &.{account(13, "Dois")}));
    try expect(loaded.journal.torn);
    try std.testing.expectError(error.InputOutput, append(&loaded, &.{account(14, "Três")}));
    try append(&loaded, &.{account(15, "Quatro")});
    loaded.deinit();
    var again = try snapshots.load(gpa, io, tmp.dir, ledger);
    defer again.deinit();
    const chart = &again.replica.?.ledger.chart;
    for ([_]u8{ 12, 13, 14 }) |refused| try expect(chart.find(@splat(refused)) == null);
    try expect(chart.find(@splat(15)) != null);
}

test "a journal that cannot start again after the snapshot does so before the next write, and nothing is lost" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    defer writing.forced_failures = 0;
    var loaded = try snapshots.load(gpa, io, tmp.dir, ledger);
    try append(&loaded, &.{ created, account(12, "Um") });
    loaded.deinit();
    loaded = try snapshots.load(gpa, io, tmp.dir, ledger);
    const old = try tmp.dir.readFileAlloc(io, journals.file_name, gpa, .limited(1 << 20));
    defer gpa.free(old);

    // The snapshot is written (its sync goes through), the journal is not renewed.
    writing.failures_after = 1;
    writing.forced_failures = 1;
    try std.testing.expectError(error.InputOutput, snapshots.compact(gpa, io, tmp.dir, &loaded));
    try equal(@as(?u64, 1), loaded.journal.behind);
    try append(&loaded, &.{account(13, "Dois")});
    loaded.deinit();
    loaded = try snapshots.load(gpa, io, tmp.dir, ledger);
    for ([_]u8{ 12, 13 }) |kept| try expect(loaded.replica.?.ledger.chart.find(@splat(kept)) != null);
    loaded.deinit();

    // The journal of before the snapshot, as a crash between the two would leave: refused by the disk once, then renewed.
    try tmp.dir.writeFile(io, .{ .sub_path = journals.file_name, .data = old });
    writing.failures_after = 1;
    writing.forced_failures = 1;
    try std.testing.expectError(error.InputOutput, snapshots.load(gpa, io, tmp.dir, ledger));
    loaded = try snapshots.load(gpa, io, tmp.dir, ledger);
    defer loaded.deinit();
    try equal(@as(u64, 1), loaded.journal.generation);
    try expect(loaded.replica.?.ledger.chart.find(@splat(12)) != null);
}

test "a ledger opens where the file system has no locks" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    writing.forced_unlocked = true;
    var loaded = try snapshots.load(gpa, io, tmp.dir, ledger);
    defer loaded.deinit();
    try append(&loaded, &.{created});
    try expect(!writing.forced_unlocked);
}
