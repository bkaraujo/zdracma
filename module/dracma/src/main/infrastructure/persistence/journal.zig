//! The journal of a ledger: a header and records of events, only appended, by one window at a time (`claim`).
const std = @import("std");
const builtin = @import("builtin");
const Allocator = std.mem.Allocator;
const Io = std.Io;

const logger = @import("commons/logger.zig");
const events = @import("domain/replication/event.zig");
const ids = @import("domain/shared/id.zig");
const record = @import("infrastructure/persistence/record.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.persistence";
/// The journal, in the directory of its ledger.
pub const file_name = "journal.bin";
/// The version of the format in the header, the same for `snapshot.bin`; a file of another is `error.Version`.
pub const version = 1;
/// The first bytes of a journal; a file without them is `error.Corrupt`.
const magic = "DRJ1";
/// Bytes before the first record: `magic`, version, reserved, ledger and generation.
pub const header_size = 32;
/// Where the generation is in the header.
const generation_at = 24;
/// Locked by the one that has the ledger open; empty, and never replaced as the journal is.
pub const lock_name = "journal.lock";

/// Calls of `sync` that fail, in the tests.
pub var forced_failures: u32 = 0;
/// Calls of `sync` that go through before those fail, in the tests.
pub var failures_after: u32 = 0;

/// The next `claim` finds a file system without locks, in the tests.
pub var forced_unlocked: bool = false;

/// `Corrupt` is told by `store.corrupt`, `Version` by `store.version`.
pub const Error = error{ Corrupt, Version, OtherLedger };

/// The lock of the ledger of `dir`, let go when the file closes (also when the process dies). It does not wait: while
/// another window has it, `error.LedgerInUse`. Where the file system has no locks (some of the network) the ledger opens
/// all the same, warned in the log: nothing keeps a second window out there.
pub fn claim(io: Io, dir: Io.Dir) !Io.File {
    return locked(io, dir) catch |err| switch (err) {
        error.WouldBlock => error.LedgerInUse,
        error.FileLocksUnsupported => {
            logger.warn(module_name, "no file locks here: another window may open the same ledger", .{});
            return dir.createFile(io, lock_name, .{ .truncate = false });
        },
        else => err,
    };
}

fn locked(io: Io, dir: Io.Dir) !Io.File {
    if (builtin.is_test and forced_unlocked) {
        forced_unlocked = false;
        return error.FileLocksUnsupported;
    }
    return dir.createFile(io, lock_name, .{ .truncate = false, .lock = .exclusive, .lock_nonblocking = true });
}

/// The journal open for writing: it owns the file and the lock, let go by `close`. `end` is where the next record goes.
pub const Journal = struct {
    io: Io,
    file: Io.File,
    ledger: ids.Id,
    generation: u64,
    end: u64,
    /// What keeps the other windows out (`claim`), once the ledger is loaded.
    lock: ?Io.File = null,
    /// A refused write may still be in the file, after `end`: it is cut out before the next one.
    torn: bool = false,
    /// The generation of a snapshot that already has all that this journal holds: it starts again, empty, under that one
    /// before anything else is written, since a journal older than the snapshot is not read.
    behind: ?u64 = null,

    pub fn close(self: *Journal) void {
        logger.trace(module_name, "journal closing", .{});
        self.file.close(self.io);
        if (self.lock) |held| held.close(self.io);
        logger.debug(module_name, "journal closed", .{});
    }

    /// Writes the events of one command, with one `sync`. An error means that none of them is kept: what got to the file
    /// is cut out of it, now or before the next write. `scratch` is an arena.
    pub fn append(self: *Journal, scratch: Allocator, list: []const events.Event) !void {
        var out: Io.Writer.Allocating = .init(scratch);

        const codec = @import("infrastructure/persistence/codec.zig");
        for (list) |event| {
            var one: Io.Writer.Allocating = .init(scratch);
            try codec.encode(&one.writer, event);
            try record.frame(&out.writer, one.written());
        }
        try self.renew();
        if (self.torn) try self.cut();
        self.keep(out.written()) catch |err| {
            self.torn = true;
            self.cut() catch |failure| logger.@"error"(module_name, "refused write not cut out: {t}", .{failure});
            return err;
        };
        self.end += out.written().len;
    }

    /// Starts the journal again under the generation of `behind`, if any. In place: a failure halfway leaves one that the
    /// snapshot still has whole, and `behind` as it was, for the next try.
    pub fn renew(self: *Journal) !void {
        const generation = self.behind orelse return;
        logger.trace(module_name, "journal starting again (generation {d})", .{generation});
        self.end = header_size;
        try self.cut();
        var bytes: [8]u8 = undefined;
        std.mem.writeInt(u64, &bytes, generation, .little);
        try self.file.writePositionalAll(self.io, &bytes, generation_at);
        try sync(self.io, self.file);
        self.generation = generation;
        self.behind = null;
    }

    fn keep(self: *Journal, bytes: []const u8) !void {
        try self.file.writePositionalAll(self.io, bytes, self.end);
        try sync(self.io, self.file);
    }

    fn cut(self: *Journal) !void {
        try self.file.setLength(self.io, self.end);
        try sync(self.io, self.file);
        self.torn = false;
    }
};

/// A journal just opened, and what was in it.
pub const Opened = struct {
    journal: Journal,
    /// The events, encoded, borrowing from `scratch`.
    payloads: []const []const u8,
    /// Bytes from the first record cut short or damaged on, taken out of the file; what the file was is kept beside it.
    discarded: u64,
};

/// Opens the journal of `ledger` in `dir`, creating it when there is none. `scratch` is an arena.
pub fn open(io: Io, dir: Io.Dir, scratch: Allocator, ledger: ids.Id) !Opened {
    logger.trace(module_name, "journal opening", .{});
    const bytes = dir.readFileAlloc(io, file_name, scratch, .limited(1 << 30)) catch |err| switch (err) {
        error.FileNotFound => return .{ .journal = try create(io, dir, ledger, 0), .payloads = &.{}, .discarded = 0 },
        else => return err,
    };
    const generation = try headerOf(bytes, ledger);
    const found = try record.scan(scratch, bytes[header_size..]);
    const end = header_size + found.end;
    if (end < bytes.len) try setAside(io, dir, bytes);
    const file = try dir.openFile(io, file_name, .{ .mode = .read_write });
    errdefer file.close(io);
    try file.setLength(io, end);
    try sync(io, file);
    const journal: Journal = .{ .io = io, .file = file, .ledger = ledger, .generation = generation, .end = end };
    logger.debug(module_name, "journal opened (generation {d})", .{generation});
    return .{ .journal = journal, .payloads = found.payloads, .discarded = bytes.len - end };
}

/// Copies beside the journal of files that were damaged, at most: no more are cut after so many.
const max_copies = 1000;

/// Keeps a copy of a damaged journal before it is cut: what comes after the damage may be whole, and is the user's.
fn setAside(io: Io, dir: Io.Dir, bytes: []const u8) !void {
    var buffer: [40]u8 = undefined;
    for (1..max_copies) |at| {
        const name = try std.fmt.bufPrint(&buffer, "journal.damaged.{d}.bin", .{at});
        const file = try fresh(io, dir, name) orelse continue;
        defer file.close(io);
        errdefer discard(io, dir, name);
        try file.writePositionalAll(io, bytes, 0);
        try sync(io, file);
        syncDirectory(dir);
        logger.warn(module_name, "journal damaged: cut, a copy kept as {s}", .{name});
        return;
    }
    return error.Corrupt;
}

// coverage: off
fn discard(io: Io, dir: Io.Dir, name: []const u8) void {
    dir.deleteFile(io, name) catch |err| logger.warn(module_name, "copy cut short not removed: {t}", .{err});
}

/// A new file `name`; null when there is one already.
// coverage: off
fn fresh(io: Io, dir: Io.Dir, name: []const u8) !?Io.File {
    return dir.createFile(io, name, .{ .exclusive = true }) catch |err| switch (err) {
        error.PathAlreadyExists => null,
        else => err,
    };
}

/// The generation, after checking the rest of the header.
fn headerOf(bytes: []const u8, ledger: ids.Id) Error!u64 {
    if (bytes.len < header_size or !std.mem.eql(u8, bytes[0..4], magic)) return error.Corrupt;
    if (std.mem.readInt(u16, bytes[4..6], .little) != version) return error.Version;
    if (!std.mem.eql(u8, bytes[8..24], &ledger)) return error.OtherLedger;
    return std.mem.readInt(u64, bytes[24..32], .little);
}

/// A journal without records, in place of any: written aside and renamed.
pub fn create(io: Io, dir: Io.Dir, ledger: ids.Id, generation: u64) !Journal {
    logger.trace(module_name, "journal creating (generation {d})", .{generation});
    var header: [header_size]u8 = @splat(0);
    header[0..4].* = magic.*;
    std.mem.writeInt(u16, header[4..6], version, .little);
    header[8..24].* = ledger;
    std.mem.writeInt(u64, header[24..32], generation, .little);
    const file = try replace(io, dir, file_name, &.{&header});
    logger.debug(module_name, "journal created (generation {d})", .{generation});
    return .{ .io = io, .file = file, .ledger = ledger, .generation = generation, .end = header_size };
}

/// Writes `parts` to `name` through a temporary file, syncing file and directory. The file stays open.
pub fn replace(io: Io, dir: Io.Dir, comptime name: []const u8, parts: []const []const u8) !Io.File {
    const temporary = name ++ ".tmp";
    const file = try dir.createFile(io, temporary, .{ .read = true });
    errdefer file.close(io);
    var at: u64 = 0;
    for (parts) |part| {
        try file.writePositionalAll(io, part, at);
        at += part.len;
    }
    try sync(io, file);
    try dir.rename(temporary, dir, name, io);
    syncDirectory(dir);
    return file;
}

/// So that what was written survives a power cut. Not in the tests: no test sees a power cut, and the thousands of
/// `fsync` of the books they write took half of their time.
fn sync(io: Io, file: Io.File) !void {
    if (builtin.is_test) {
        if (forced_failures == 0) return;
        if (failures_after > 0) {
            failures_after -= 1;
            return;
        }
        forced_failures -= 1;
        return error.InputOutput;
    }
    try file.sync(io);
}

/// So that the rename survives a power cut; where the system can't, it is left to it. Not in the tests, like `sync`.
fn syncDirectory(dir: Io.Dir) void {
    if (builtin.os.tag == .linux and !builtin.is_test) _ = std.os.linux.fsync(dir.handle);
}
