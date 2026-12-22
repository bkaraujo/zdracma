// imports: 12
//! The ledger of this device on disk: loaded from the snapshot and the journal; each change is a list of events,
//! written to the journal (one `sync`) and only then applied. A new ledger starts with its five roots. In the
//! standalone mode the ledger is the one chosen, in the database (`attach`): each change is applied, then kept by the
//! store; what the store refuses is undone (the ledger is read again) and said as the notice.
const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;

const stores = @import("application/ports/ledger_store.zig");
const logger = @import("commons/logger.zig");
const ledgers = @import("domain/ledger/ledger.zig");
const events = @import("domain/replication/event.zig");
const hlcs = @import("domain/replication/hlc.zig");
const replicas = @import("domain/replication/replica.zig");
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const journals = @import("infrastructure/persistence/journal.zig");
const notices = @import("infrastructure/ui/shell/notices.zig");

const module_name: []const u8 = "dracma.infrastructure.ui.shell";
pub const Book = struct {
    io: Io,
    /// On disk; none in the database.
    journal: ?journals.Journal,
    replica: replicas.Replica,
    device: Id,
    clock: hlcs.Clock,
    /// Goes up on every change, so that a screen knows when what it computed of the ledger is old.
    version: u64 = 0,
    /// What the last change was, for its notice.
    notice: notices.Notice = .{},
    /// The database the ledger is kept in, in the standalone mode.
    attached: ?Attached = null,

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

    /// The ledger `id` of `store`, as it is kept there.
    pub fn attach(gpa: Allocator, io: Io, store: stores.LedgerStore, id: Id) !Book {
        logger.trace(module_name, "book attaching", .{});
        const replica = try store.load(gpa, id);
        const attached: Attached = .{ .store = store, .gpa = gpa };
        return .{ .io = io, .journal = null, .replica = replica, .device = ids.random(io), .clock = .{}, .attached = attached };
    }

    pub fn close(self: *Book) void {
        logger.trace(module_name, "book closing", .{});
        if (self.journal) |*journal| journal.close();
        self.replica.deinit();
    }

    pub fn ledger(self: *const Book) *const ledgers.Ledger {
        return &self.replica.ledger;
    }

    /// The book as the port of the use cases of changes; valid while `self` is.
    pub fn port(self: *Book) @import("application/ports/ledger_book.zig").LedgerBook {
        return .{ .context = self, .replica_fn = replicaOf, .write_fn = writeOf };
    }

    fn replicaOf(context: *anyopaque) *const replicas.Replica {
        const self: *Book = @ptrCast(@alignCast(context));
        return &self.replica;
    }

    fn writeOf(context: *anyopaque, scratch: Allocator, payloads: []const events.Payload) anyerror!void {
        const self: *Book = @ptrCast(@alignCast(context));
        return self.write(scratch, payloads);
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
        if (self.journal) |*journal| try journal.append(scratch, list);

        const reduce = @import("domain/replication/reduce.zig");
        for (list) |event| _ = try reduce.receive(&self.replica, scratch, event);
        self.version +%= 1;
        self.notice = try .of(payloads);
        if (self.attached) |found| found.store.persist(scratch, &self.replica, payloads) catch |err| self.undo(found, err);
    }

    /// What the store refused is not kept: the ledger is read again, and the notice says why.
    fn undo(self: *Book, found: Attached, err: anyerror) void {
        logger.warn(module_name, "change not kept: {t}", .{err});
        self.notice.set(switch (err) {
            error.Denied => denied,
            error.Changed => changed,
            else => unkept,
        });
        const fresh = found.store.load(found.gpa, self.replica.ledger.id) catch |failure| {
            logger.@"error"(module_name, "ledger not read again: {t}", .{failure});
            return;
        };
        self.replica.deinit();
        self.replica = fresh;
    }

    /// Shows `text` as the notice of this frame, with nothing written: what the screen did (a line added to an
    /// entry being edited), or a write through the facades, which the book doesn't see.
    pub fn say(self: *Book, text: []const u8) void {
        self.version +%= 1;
        self.notice.set(text);
    }
};

/// Where the ledgers of the standalone mode are: opens the one chosen as a book.
pub const Library = struct {
    gpa: Allocator,
    io: Io,
    store: stores.LedgerStore,

    pub fn open(self: Library, id: Id) !Book {
        return Book.attach(self.gpa, self.io, self.store, id);
    }
};

/// The store of the database, and the allocator the ledger read again goes to.
pub const Attached = struct { store: stores.LedgerStore, gpa: Allocator };

pub const denied = "Seu papel neste livro não permite gravar.";
pub const unkept = "Não foi possível gravar no banco de dados.";
pub const changed = "Outra pessoa alterou o livro; ele foi lido de novo.";
pub const unread = "Não foi possível abrir o livro no banco de dados.";

/// A clock whose next stamp comes after every event applied.
fn clockAfter(replica: replicas.Replica) hlcs.Clock {
    return .{ .last = @bitCast(replica.last.hlc) };
}
