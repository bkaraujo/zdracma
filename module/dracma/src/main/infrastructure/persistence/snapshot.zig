//! Loading a ledger from the snapshot and the journal, and compacting the journal into a snapshot.
//! `snapshot.bin` = `DRS1`, version, reserved, ledger, generation, CRC-32, size; then the key of the last event and
//! the records of the state.
const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;

const events = @import("domain/replication/event.zig");
const replicas = @import("domain/replication/replica.zig");
const states = @import("domain/replication/snapshot.zig");
const ids = @import("domain/shared/id.zig");
const codec = @import("infrastructure/persistence/codec.zig");
const journals = @import("infrastructure/persistence/journal.zig");
const record = @import("infrastructure/persistence/record.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.persistence";
/// The snapshot, in the directory of its ledger, beside the journal.
pub const file_name = "snapshot.bin";
/// The first bytes of a snapshot.
const magic = "DRS1";
/// Bytes before the body: `magic`, version, reserved, ledger, generation, CRC-32 and size of the body.
const header_size = 40;
/// Bytes of the key of the last event, at the start of the body: its time (8), device (16) and id (16).
const key_size = 40;

/// A ledger open in this window: its journal, locked until `deinit`, and its state. `discarded` is how many bytes the
/// journal had after its last whole record.
pub const Loaded = struct {
    journal: journals.Journal,
    /// Null until the event that creates the ledger.
    replica: ?replicas.Replica,
    discarded: u64,

    pub fn deinit(self: *Loaded) void {
        self.journal.close();
        if (self.replica) |*replica| replica.deinit();
    }
};

/// What `snapshot.bin` holds: its generation and, after the header, the key and the records; `body` is null without the
/// file.
const Snapshot = struct { generation: u64 = 0, body: ?[]const u8 = null };

/// The ledger of `dir`: the snapshot, and then the events of the journal after it. It is this window's until closed:
/// `error.LedgerInUse` while another one has it.
pub fn load(gpa: Allocator, io: Io, dir: Io.Dir, ledger: ids.Id) !Loaded {
    const logger = @import("commons/logger.zig");
    logger.trace(module_name, "snapshot loading", .{});
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const scratch = arena.allocator();
    // Before any reading: the other window may be writing.
    const lock = try journals.claim(io, dir);
    errdefer lock.close(io);
    const snapshot = try read(io, dir, scratch, ledger);
    var opened = try journals.open(io, dir, scratch, ledger);
    errdefer opened.journal.close();
    // A journal older than the snapshot is already in it.
    if (opened.journal.generation < snapshot.generation) {
        opened.payloads = &.{};
        opened.discarded = 0;
        opened.journal.behind = snapshot.generation;
        try opened.journal.renew();
    }
    var replica = if (snapshot.body) |body| try restored(gpa, scratch, ledger, body) else null;
    errdefer if (replica) |*built| built.deinit();
    const list = try scratch.alloc(events.Event, opened.payloads.len);
    for (list, opened.payloads) |*event, payload| event.* = try codec.decode(scratch, payload);

    const reduce = @import("domain/replication/reduce.zig");
    if (replica) |*built| {
        for (list) |event| _ = try reduce.receive(built, scratch, event);
    } else if (list.len > 0) {
        replica = try reduce.reduce(gpa, list);
    }
    opened.journal.lock = lock;
    return .{ .journal = opened.journal, .replica = replica, .discarded = opened.discarded };
}

fn read(io: Io, dir: Io.Dir, scratch: Allocator, ledger: ids.Id) !Snapshot {
    const bytes = dir.readFileAlloc(io, file_name, scratch, .limited(1 << 30)) catch |err| switch (err) {
        error.FileNotFound => return .{},
        else => return err,
    };
    if (bytes.len < header_size + key_size or !std.mem.eql(u8, bytes[0..4], magic)) return error.Corrupt;
    if (std.mem.readInt(u16, bytes[4..6], .little) != journals.version) return error.Version;
    if (!std.mem.eql(u8, bytes[8..24], &ledger)) return error.OtherLedger;
    const body = bytes[header_size..];
    if (std.mem.readInt(u32, bytes[36..40], .little) != body.len) return error.Corrupt;
    if (std.mem.readInt(u32, bytes[32..36], .little) != record.crc(body)) return error.Corrupt;
    return .{ .generation = std.mem.readInt(u64, bytes[24..32], .little), .body = body };
}

fn restored(gpa: Allocator, scratch: Allocator, ledger: ids.Id, body: []const u8) !replicas.Replica {
    const found = try record.scan(scratch, body[key_size..]);
    const payloads = try scratch.alloc(events.Payload, found.payloads.len);
    for (payloads, found.payloads) |*payload, bytes| payload.* = (try codec.decode(scratch, bytes)).payload;
    var replica = try states.restore(gpa, ledger, payloads);
    replica.last = .{
        .hlc = std.mem.readInt(u64, body[0..8], .little),
        .device = body[8..24].*,
        .id = body[24..40].*,
    };
    return replica;
}

/// Writes the state as the snapshot and starts the journal again, empty; when that fails, it is done
/// before the next write. Only for events nothing late can precede.
pub fn compact(gpa: Allocator, io: Io, dir: Io.Dir, loaded: *Loaded) !void {
    const replica = if (loaded.replica) |*present| present else return;
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const scratch = arena.allocator();
    const body = try bodyOf(scratch, replica);
    const generation = loaded.journal.generation + 1;
    var header: [header_size]u8 = @splat(0);
    header[0..4].* = magic.*;
    std.mem.writeInt(u16, header[4..6], journals.version, .little);
    header[8..24].* = loaded.journal.ledger;
    std.mem.writeInt(u64, header[24..32], generation, .little);
    std.mem.writeInt(u32, header[32..36], record.crc(body), .little);
    std.mem.writeInt(u32, header[36..40], @intCast(body.len), .little);
    const written = try journals.replace(io, dir, file_name, &.{ &header, body });
    written.close(io);
    // From here on nothing may go under the old generation, even if the journal cannot start again now.
    loaded.journal.behind = generation;
    try loaded.journal.renew();
}

fn bodyOf(scratch: Allocator, replica: *const replicas.Replica) ![]const u8 {
    var out: Io.Writer.Allocating = .init(scratch);
    var key: [key_size]u8 = undefined;
    std.mem.writeInt(u64, key[0..8], replica.last.hlc, .little);
    key[8..24].* = replica.last.device;
    key[24..40].* = replica.last.id;
    try out.writer.writeAll(&key);
    const none: events.Header = .{ .id = @splat(0), .ledger = replica.ledger.id, .device = @splat(0), .hlc = .{} };
    for (try states.state(scratch, replica)) |payload| {
        var one: Io.Writer.Allocating = .init(scratch);
        try codec.encode(&one.writer, .{ .header = none, .payload = payload });
        try record.frame(&out.writer, one.written());
    }
    return out.written();
}
