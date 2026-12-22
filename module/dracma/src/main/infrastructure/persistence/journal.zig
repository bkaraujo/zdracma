//! The journal of a ledger: a header and records of events, only appended.
const std = @import("std");
const builtin = @import("builtin");
const Allocator = std.mem.Allocator;
const Io = std.Io;

const logger = @import("commons/logger.zig");
const events = @import("domain/replication/event.zig");
const ids = @import("domain/shared/id.zig");
const record = @import("infrastructure/persistence/record.zig");

const module_name: []const u8 = "dracma.infrastructure.persistence";
pub const file_name = "journal.bin";
pub const version = 1;
const magic = "DRJ1";
pub const header_size = 32;

/// `Corrupt` is told by `store.corrupt`, `Version` by `store.version`.
pub const Error = error{ Corrupt, Version, OtherLedger };

pub const Journal = struct {
    io: Io,
    file: Io.File,
    ledger: ids.Id,
    generation: u64,
    end: u64,

    pub fn close(self: *Journal) void {
        logger.trace(module_name, "journal closing", .{});
        self.file.close(self.io);
    }

    /// Writes the events of one command, with one `sync`. `scratch` is an arena.
    pub fn append(self: *Journal, scratch: Allocator, list: []const events.Event) !void {
        var out: Io.Writer.Allocating = .init(scratch);

        const codec = @import("infrastructure/persistence/codec.zig");
        for (list) |event| {
            var one: Io.Writer.Allocating = .init(scratch);
            try codec.encode(&one.writer, event);
            try record.frame(&out.writer, one.written());
        }
        try self.file.writePositionalAll(self.io, out.written(), self.end);
        try sync(self.io, self.file);
        self.end += out.written().len;
    }
};

pub const Opened = struct {
    journal: Journal,
    /// The events, encoded, borrowing from `scratch`.
    payloads: []const []const u8,
    /// Bytes of a tail cut short, taken out of the file.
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
    const file = try dir.openFile(io, file_name, .{ .mode = .read_write });
    errdefer file.close(io);
    try file.setLength(io, end);
    try sync(io, file);
    const journal: Journal = .{ .io = io, .file = file, .ledger = ledger, .generation = generation, .end = end };
    return .{ .journal = journal, .payloads = found.payloads, .discarded = bytes.len - end };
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
    if (builtin.is_test) return;
    try file.sync(io);
}

/// So that the rename survives a power cut; where the system can't, it is left to it. Not in the tests, like `sync`.
fn syncDirectory(dir: Io.Dir) void {
    if (builtin.os.tag == .linux and !builtin.is_test) _ = std.os.linux.fsync(dir.handle);
}
