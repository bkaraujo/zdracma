// imports: 14
//! The ledger of this device on disk: loaded from the snapshot and the journal; each change is a list of events,
//! written to the journal (one `sync`) and only then applied. A new ledger starts with its five roots. In the
//! standalone mode the ledger is the one chosen, in the database (`attach`): each change is applied, then kept by the
//! store; what the store refuses is answered to the screen as a refusal and undone: the ledger is read again or, when
//! that fails too, put back as it was, and then no change is taken until it is read. The texts of a frame point into the
//! replica, so the one that takes its place waits for the start of the next frame (`renew`).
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
const Refusal = @import("domain/shared/refusal.zig").Refusal;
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
    /// Which reading of the ledger this is, made at random: another ledger, or this one read again, has another.
    reading: Id,
    /// What the last change was, for its notice.
    notice: notices.Notice = .{},
    /// The database the ledger is kept in, in the standalone mode.
    attached: ?Attached = null,
    /// The replica that takes the place of this one at the start of the next frame.
    pending: ?replicas.Replica = null,
    /// What is kept could not be read after a change was refused: it is read before any other change.
    unread: bool = false,
    /// The session ended on the server: the window goes back to Entrar.
    expired: bool = false,

    /// The ledger `id` of `dir`, made when there is none.
    // parameters: 6
    pub fn open(gpa: Allocator, io: Io, dir: Io.Dir, scratch: Allocator, id: Id, device: Id) !Book {
        logger.trace(module_name, "book opening", .{});
        const snapshots = @import("infrastructure/persistence/snapshot.zig");
        var loaded = try snapshots.load(gpa, io, dir, id);
        if (loaded.replica) |replica| {
            const clock = clockAfter(replica);
            var book: Book = .{
                .io = io,
                .journal = loaded.journal,
                .replica = replica,
                .device = device,
                .clock = clock,
                .reading = ids.random(io),
            };
            if (loaded.discarded > 0) book.say(damaged);
            return book;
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
            .reading = ids.random(io),
        };
        errdefer book.replica.deinit();
        try book.apply(scratch, &.{.{ .ledger_created = .{ .roots = roots } }});
        return book;
    }

    /// The ledger `id` of `store`, as it is kept there.
    pub fn attach(gpa: Allocator, io: Io, store: stores.LedgerStore, id: Id) !Book {
        logger.trace(module_name, "book attaching", .{});
        const replica = try store.load(gpa, id);
        const attached: Attached = .{ .store = store, .gpa = gpa };
        return .{
            .io = io,
            .journal = null,
            .replica = replica,
            .device = ids.random(io),
            .clock = .{},
            .reading = ids.random(io),
            .attached = attached,
        };
    }

    pub fn close(self: *Book) void {
        logger.trace(module_name, "book closing", .{});
        if (self.journal) |*journal| journal.close();
        if (self.pending) |*fresh| fresh.deinit();
        self.replica.deinit();
    }

    pub fn ledger(self: *const Book) *const ledgers.Ledger {
        return &self.replica.ledger;
    }

    /// What tells the ledger read now from any other, and from itself before a change.
    pub fn stamp(self: *const Book) Stamp {
        return .{ .reading = self.reading, .version = self.version };
    }

    /// Puts in place the ledger read again after a refusal. Only at the start of a frame, before anything points into it.
    pub fn renew(self: *Book) void {
        const fresh = self.pending orelse return;
        self.replica.deinit();
        self.replica = fresh;
        self.pending = null;
        self.reading = ids.random(self.io);
    }

    /// The book as the port of the use cases of changes; valid while `self` is.
    pub fn port(self: *Book) @import("application/ports/ledger_book.zig").LedgerBook {
        return .{ .context = self, .replica_fn = replicaOf, .write_fn = writeOf };
    }

    fn replicaOf(context: *anyopaque) *const replicas.Replica {
        const self: *Book = @ptrCast(@alignCast(context));
        return &self.replica;
    }

    fn writeOf(context: *anyopaque, scratch: Allocator, payloads: []const events.Payload) anyerror!?Refusal {
        const self: *Book = @ptrCast(@alignCast(context));
        return self.write(scratch, payloads);
    }

    /// Writes the events of one change and applies them; why, when the store did not keep them. `scratch` is an arena.
    pub fn write(self: *Book, scratch: Allocator, payloads: []const events.Payload) !?Refusal {
        const found = self.attached orelse {
            self.apply(scratch, payloads) catch |err| return if (err == error.NotKept) .rule("ledger.write.disk") else err;
            return null;
        };
        // Decided on a ledger about to be replaced.
        if (self.pending != null) return again;
        if (self.unread) {
            self.read(found) catch |err| return self.refused(err);
            return again;
        }
        const snapshot = @import("domain/replication/snapshot.zig");
        const before = try snapshot.state(scratch, &self.replica);
        try self.apply(scratch, payloads);
        found.store.persist(scratch, &self.replica, payloads) catch |err| {
            logger.warn(module_name, "change not kept: {t}", .{err});
            self.notice = .{};
            self.read(found) catch |failure| {
                logger.@"error"(module_name, "ledger not read again: {t}", .{failure});
                self.unread = true;
                self.pending = try snapshot.restore(found.gpa, self.replica.ledger.id, before);
                const why = self.refused(failure);
                // It says the ledger was read again.
                if (err == error.Changed) return why;
            };
            return self.refused(err);
        };
        return null;
    }

    /// The events in the journal, where there is one, and then in the ledger; `error.NotKept` when the journal is not
    /// written, and then nothing changed.
    fn apply(self: *Book, scratch: Allocator, payloads: []const events.Payload) !void {
        const list = try scratch.alloc(events.Event, payloads.len);
        const now: u64 = @intCast(@max(Io.Clock.real.now(self.io).toMilliseconds(), 0));
        for (list, payloads) |*event, payload| {
            const stamped = try self.clock.tick(now);
            const header: events.Header = .{ .id = ids.random(self.io), .ledger = self.replica.ledger.id, .device = self.device, .hlc = stamped };
            event.* = .{ .header = header, .payload = payload };
        }
        if (self.journal) |*journal| journal.append(scratch, list) catch |err| {
            logger.warn(module_name, "change not written to the journal: {t}", .{err});
            return error.NotKept;
        };

        const reduce = @import("domain/replication/reduce.zig");
        for (list) |event| _ = try reduce.receive(&self.replica, scratch, event);
        self.version +%= 1;
        self.notice = try .of(payloads);
    }

    /// Reads the ledger as it is kept, for the next frame.
    fn read(self: *Book, found: Attached) !void {
        self.pending = try found.store.load(found.gpa, self.replica.ledger.id);
        self.unread = false;
    }

    /// What `err`, of the store, says to the user.
    fn refused(self: *Book, err: anyerror) Refusal {
        if (err == error.Expired) self.expired = true;
        return .rule(switch (err) {
            error.Denied => "ledger.write.denied",
            error.Changed => "ledger.changed",
            error.Expired => "access.session.expired",
            error.Unreachable => "server.unreachable",
            error.Unclaimed => "storage.unclaimed",
            else => "ledger.write.failed",
        });
    }

    /// Shows `text` as the notice of this frame, with nothing written: what the screen did (a line added to an
    /// entry being edited), or a write through the facades, which the book doesn't see.
    pub fn say(self: *Book, text: []const u8) void {
        self.version +%= 1;
        self.notice.set(text);
    }
};

/// The journal was damaged from some change on: the book goes on without what came after.
pub const damaged = "Parte do livro estava danificada; há uma cópia na pasta de dados";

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

/// The ledger as a reading and what changed since: what was computed at one stamp is old at any other.
pub const Stamp = struct { reading: Id, version: u64 };

/// The change was decided on a ledger that is no longer the one kept.
const again: Refusal = .rule("ledger.write.again");
pub const unread = "Não foi possível abrir o livro no banco de dados.";

/// A clock whose next stamp comes after every event applied.
fn clockAfter(replica: replicas.Replica) hlcs.Clock {
    return .{ .last = @bitCast(replica.last.hlc) };
}
