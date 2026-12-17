//! The ledger of this device on disk: loaded from the snapshot and the journal; each change is a list of events,
//! written to the journal (one `sync`) and only then applied. A new ledger starts with its five roots.
const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;

const notices = @import("infrastructure/ui/shell/notices.zig");
const logger = @import("commons/logger.zig");
const ledgers = @import("domain/ledger/ledger.zig");
const events = @import("domain/replication/event.zig");
const hlcs = @import("domain/replication/hlc.zig");
const replicas = @import("domain/replication/replica.zig");
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const journals = @import("infrastructure/persistence/journal.zig");

const module_name: []const u8 = "dracma.infrastructure.ui.shell";
pub const Book = struct {
    io: Io,
    journal: journals.Journal,
    replica: replicas.Replica,
    device: Id,
    clock: hlcs.Clock,
    /// Goes up on every change, so that a screen knows when what it computed of the ledger is old.
    version: u64 = 0,
    /// What the last change was, for its notice.
    notice: notices.Notice = .{},

    /// The ledger `id` of `dir`, made when there is none.
    // parameters: 6
    pub fn open(gpa: Allocator, io: Io, dir: Io.Dir, scratch: Allocator, id: Id, device: Id) !Book {
        logger.trace(module_name, "book opening", .{});
        const snapshots = @import("infrastructure/persistence/snapshot.zig");
        var loaded = try snapshots.load(gpa, io, dir, id);
        if (loaded.replica) |replica| {
            return .{ .io = io, .journal = loaded.journal, .replica = replica, .device = device, .clock = clockAfter(replica) };
        }
        errdefer loaded.journal.close();
        var roots: [5]Id = undefined;
        for (&roots) |*root| root.* = ids.random(io);
        var book: Book = .{
            .io = io,
            .journal = loaded.journal,
            .replica = try .init(gpa, id, roots),
            .device = device,
            .clock = .{},
        };
        errdefer book.replica.deinit();
        try book.write(scratch, &.{.{ .ledger_created = .{ .roots = roots } }});
        return book;
    }

    pub fn close(self: *Book) void {
        logger.trace(module_name, "book closing", .{});
        self.journal.close();
        self.replica.deinit();
    }

    pub fn ledger(self: *const Book) *const ledgers.Ledger {
        return &self.replica.ledger;
    }

    /// Writes the events of one change and applies them. `scratch` is an arena.
    pub fn write(self: *Book, scratch: Allocator, payloads: []const events.Payload) !void {
        const list = try scratch.alloc(events.Event, payloads.len);
        const now: u64 = @intCast(@max(Io.Clock.real.now(self.io).toMilliseconds(), 0));
        for (list, payloads) |*event, payload| {
            const stamp = try self.clock.tick(now);
            const header: events.Header = .{ .id = ids.random(self.io), .ledger = self.replica.ledger.id, .device = self.device, .hlc = stamp };
            event.* = .{ .header = header, .payload = payload };
        }
        try self.journal.append(scratch, list);

        const reduce = @import("domain/replication/reduce.zig");
        for (list) |event| _ = try reduce.receive(&self.replica, scratch, event);
        self.version +%= 1;
        self.notice = try .of(payloads);
    }

    /// Shows `text` as the notice of this frame, with nothing written: what the screen did (a line added to an
    /// entry being edited), or a write through the facades, which the book doesn't see.
    pub fn say(self: *Book, text: []const u8) void {
        self.version +%= 1;
        self.notice.set(text);
    }
};

/// A clock whose next stamp comes after every event applied.
fn clockAfter(replica: replicas.Replica) hlcs.Clock {
    return .{ .last = @bitCast(replica.last.hlc) };
}
