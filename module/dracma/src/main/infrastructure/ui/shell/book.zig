// imports: 19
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
const Refusal = @import("domain/shared.zig").refusal.Refusal;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const messages = @import("domain/shared.zig").messages;
const journals = @import("infrastructure/persistence/journal.zig");
const copies = @import("infrastructure/ui/shell/copy.zig");
const notices = @import("infrastructure/ui/shell/notices.zig");
const Runner = @import("infrastructure/ui/shell/runner.zig").Runner;

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.ui.shell";
/// An open ledger and where its changes are kept: the journal of this device, or the store it is attached to. It owns
/// the replica and the journal until `close`.
pub const Book = struct {
    io: Io,
    /// On disk; none in the database.
    journal: ?journals.Journal,
    replica: replicas.Replica,
    device: Id,
    clock: hlcs.Clock,
    /// Goes up on every change, so that a screen knows when what it computed of the ledger is old.
    version: u64 = 0,
    /// Goes up on every notice, so that the window tells it once: one that comes with nothing written (`say`) leaves
    /// `version`, and what the screens computed, as it is.
    said: u64 = 0,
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
    /// A change the store may or may not have kept, until the ledger is read again.
    doubt: ?Doubt = null,
    /// Where the changes of a ledger kept in the database go and come back from; none, and they are made at once.
    runner: ?*Runner = null,
    /// Where the work of this device that goes with the book (a file to import) is done; none, as a change.
    local: ?*Runner = null,
    /// The number of the change on its way, while there is one.
    flight: ?u32 = null,
    /// The last number given to a change sent.
    sent: u32 = 0,
    /// How the last change ended, until it is taken.
    answer: ?Answer = null,
    /// Where a draft keeps what was written to it, to be sent as one change.
    record: ?Record = null,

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
            logger.debug(module_name, "book opened", .{});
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
        logger.debug(module_name, "book created", .{});
        return book;
    }

    /// The ledger `id` of `store`, as it is kept there.
    pub fn attach(gpa: Allocator, io: Io, store: stores.LedgerStore, id: Id) !Book {
        const library: Library = .{ .gpa = gpa, .io = io, .store = store };
        return library.open(id);
    }

    /// The ledger read, whose changes go to `store`.
    fn fromStore(gpa: Allocator, io: Io, store: stores.LedgerStore, replica: replicas.Replica) Book {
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
        if (self.doubt) |*doubt| doubt.arena.deinit();
        self.replica.deinit();
        logger.debug(module_name, "book closed", .{});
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
        const found = self.attached orelse return self.writeHere(scratch, payloads);
        // Decided on a ledger about to be replaced.
        if (self.pending != null) return again;
        if (self.flight != null) return busy;
        if (self.runner) |runner| return self.send(runner, found, scratch, payloads);
        if (self.unread) {
            self.read(found) catch |err| return self.refused(err);
            return try self.settle(scratch);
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
                if (unknown(err)) self.doubt = try .of(found.gpa, payloads);
                // It says the ledger was read again.
                if (err == error.Changed) return why;
            };
            if (try self.kept(found.gpa, scratch, err, payloads)) {
                self.notice = try .of(payloads);
                return null;
            }
            return self.refused(err);
        };
        return null;
    }

    /// `write` for the book of this device, whose journal takes it: on the runner where there is one.
    fn writeHere(self: *Book, scratch: Allocator, payloads: []const events.Payload) !?Refusal {
        if (self.flight != null) return busy;
        if (self.journal != null) if (self.runner) |runner| return self.send(runner, null, scratch, payloads);
        self.apply(scratch, payloads) catch |err| return if (err == error.NotKept) .rule("ledger.write.disk") else err;
        return null;
    }

    /// Whether the change that failed with `err` is in the ledger read again after it, when one was.
    fn kept(self: *const Book, gpa: Allocator, scratch: Allocator, err: anyerror, payloads: []const events.Payload) !bool {
        if (self.unread or !unknown(err)) return false;
        return self.holds(gpa, scratch, payloads);
    }

    /// What is said of the change asked while the ledger had to be read first, now that it was: that the one in doubt
    /// was kept, so that it is not made twice, or that this one is to be asked again.
    fn settle(self: *Book, scratch: Allocator) !Refusal {
        const doubt = self.doubt orelse return again;
        self.doubt = null;
        defer doubt.arena.deinit();
        return if (try self.holds(doubt.arena.child_allocator, scratch, doubt.payloads)) saved else again;
    }

    /// Whether the ledger read again, waiting for the next frame, has what `payloads` do.
    // unwraps: 1
    fn holds(self: *const Book, gpa: Allocator, scratch: Allocator, payloads: []const events.Payload) !bool {
        const confirm = @import("infrastructure/ui/shell/confirm.zig");
        // Asked only once the ledger was read.
        return confirm.holds(gpa, scratch, &self.pending.?, payloads);
    }

    /// Whether a change takes a trip to the runner before it is kept.
    pub fn deferred(self: *const Book) bool {
        return self.runner != null and (self.attached != null or self.journal != null);
    }

    /// A copy of the ledger in memory alone, which keeps in `record` what is written to it: many changes made on it are
    /// sent as one (`write`). `close` it.
    pub fn draft(self: *const Book, gpa: Allocator, record: Record) !Book {
        const snapshot = @import("domain/replication/snapshot.zig");
        const state = try snapshot.state(record.arena, &self.replica);
        var copy = self.*;
        copy.replica = try snapshot.restore(gpa, self.replica.ledger.id, state);
        copy.journal = null;
        copy.attached = null;
        copy.runner = null;
        copy.flight = null;
        copy.pending = null;
        copy.doubt = null;
        copy.record = record;
        return copy;
    }

    /// Sends the change to the runner: it is made on a copy of the ledger, which takes the place of this one when the
    /// store keeps it, or the journal of this device (`found` null) has it on disk. Until then the screens show the ledger as it is.
    fn send(self: *Book, runner: *Runner, found: ?Attached, scratch: Allocator, payloads: []const events.Payload) !?Refusal {
        const gpa = self.replica.arena.child_allocator;
        var change: Change = .{ .ticket = self.sent +% 1, .book = self, .found = found, .arena = .init(gpa), .payloads = &.{}, .next = null };
        errdefer change.arena.deinit();

        change.payloads = try copies.deep(change.arena.allocator(), payloads);
        if (!self.unread) {
            const snapshot = @import("domain/replication/snapshot.zig");
            const state = try snapshot.state(scratch, &self.replica);
            var next = try snapshot.restore(gpa, self.replica.ledger.id, state);
            errdefer next.deinit();
            var applied = self.*;
            applied.replica = next;
            const stamped = try applied.headed(change.arena.allocator(), change.payloads);
            if (found == null) change.events = stamped;
            try applied.keep(scratch, stamped, payloads);
            self.clock = applied.clock;
            change.notice = applied.notice;
            change.next = applied.replica;
        }
        errdefer if (change.next) |*next| next.deinit();
        try runner.submit(Change, change);
        self.sent = change.ticket;
        self.flight = change.ticket;
        self.answer = null;
        return null;
    }

    /// Whether a change is on its way.
    pub fn writing(self: *const Book) bool {
        return self.flight != null;
    }

    /// Reads the ledger again as it is kept (F5), in the queue of the changes: until it lands a change is refused, as it
    /// would be decided on the ledger about to be replaced. Nothing while a change is on its way. The ledger of this
    /// device, which no one else writes, is already as it is on disk.
    pub fn reload(self: *Book) !void {
        if (self.flight != null or self.pending != null) return;
        const found = self.attached orelse return self.say(reloaded);
        const gpa = self.replica.arena.child_allocator;
        const ticket = self.sent +% 1;
        var change: Change = .{ .ticket = ticket, .book = self, .found = found, .arena = .init(gpa), .payloads = &.{}, .next = null, .reload = true };
        if (self.runner) |runner| try runner.submit(Change, change);
        self.sent = ticket;
        self.flight = ticket;
        self.answer = null;
        if (self.runner != null) return;
        defer change.deinit();
        change.work();
        change.land();
    }

    /// How the change `ticket` ended, once: null while it is on its way.
    pub fn take(self: *Book, ticket: u32) ?Answer {
        const answer = self.answer orelse return null;
        if (answer.ticket != ticket) return null;
        self.answer = null;
        return answer;
    }

    /// Ends the change on its way with `refusal`, or with none when the store kept it.
    fn answered(self: *Book, ticket: u32, refusal: ?Refusal) void {
        self.answer = .{ .ticket = ticket, .refusal = refusal };
        self.flight = null;
    }

    /// The events in the journal, where there is one, and then in the ledger; `error.NotKept` when the journal is not
    /// written, and then nothing changed.
    fn apply(self: *Book, scratch: Allocator, payloads: []const events.Payload) !void {
        const list = try self.headed(scratch, payloads);
        if (self.journal) |*journal| journal.append(scratch, list) catch |err| {
            logger.warn(module_name, "change not written to the journal: {t}", .{err});
            return error.NotKept;
        };
        try self.keep(scratch, list, payloads);
    }

    /// `payloads` as events of this device, made now.
    fn headed(self: *Book, scratch: Allocator, payloads: []const events.Payload) ![]const events.Event {
        const list = try scratch.alloc(events.Event, payloads.len);
        const now: u64 = @intCast(@max(Io.Clock.real.now(self.io).toMilliseconds(), 0));
        for (list, payloads) |*event, payload| {
            const stamped = try self.clock.tick(now);
            const header: events.Header = .{ .id = ids.random(self.io), .ledger = self.replica.ledger.id, .device = self.device, .hlc = stamped };
            event.* = .{ .header = header, .payload = payload };
        }
        return list;
    }

    /// Applies the events of a change to the ledger in memory.
    fn keep(self: *Book, scratch: Allocator, list: []const events.Event, payloads: []const events.Payload) !void {
        const reduce = @import("domain/replication/reduce.zig");
        const created = self.creates(payloads);
        for (list) |event| _ = try reduce.receive(&self.replica, scratch, event);
        self.version +%= 1;
        self.said +%= 1;
        self.notice = try .of(payloads);
        if (created) self.notice.set(messages.text("shell.notice.rule.created"));
        if (self.record) |record| for (payloads) |payload| try record.list.append(record.arena, try copies.deep(record.arena, payload));
    }

    /// Whether the change is a prefix of the import the ledger does not have yet: its event is that of one changed.
    fn creates(self: *const Book, payloads: []const events.Payload) bool {
        if (payloads.len != 1 or payloads[0] != .rule_saved) return false;
        return !self.replica.ledger.rules.map.contains(payloads[0].rule_saved.id);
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

    /// What `err`, of reading the ledger again when asked, says to the user.
    fn unloaded(self: *Book, err: anyerror) Refusal {
        return switch (err) {
            error.Expired, error.Unreachable, error.Unclaimed => self.refused(err),
            else => .rule("shell.reload.failed"),
        };
    }

    /// Shows `text` as the notice of this frame, with nothing written: what the screen did (a line added to an
    /// entry being edited), or a write through the facades, which the book doesn't see.
    pub fn say(self: *Book, text: []const u8) void {
        self.said +%= 1;
        self.notice.set(text);
    }
};

/// What was written to a draft, in an arena of its own.
pub const Record = struct { arena: Allocator, list: *std.ArrayList(events.Payload) };

/// How a change sent ended.
pub const Answer = struct { ticket: u32, refusal: ?Refusal };

/// The payloads of a change the store may or may not have kept, in an arena of its own.
const Doubt = struct {
    arena: std.heap.ArenaAllocator,
    payloads: []const events.Payload,

    fn of(gpa: Allocator, payloads: []const events.Payload) Allocator.Error!Doubt {
        var arena: std.heap.ArenaAllocator = .init(gpa);
        errdefer arena.deinit();
        const copy = try copies.deep(arena.allocator(), payloads);
        return .{ .arena = arena, .payloads = copy };
    }
};

/// Whether after `err` the change may have been kept: not when the store said who may not write.
fn unknown(err: anyerror) bool {
    return switch (err) {
        error.Denied, error.Expired, error.Unclaimed => false,
        else => true,
    };
}

/// A change on its way to the store. `next` is the ledger with it; none when the ledger has to be read first.
const Change = struct {
    ticket: u32,
    book: *Book,
    /// The store of the database; null for the journal of this device, which `events` go to.
    found: ?Attached,
    arena: std.heap.ArenaAllocator,
    payloads: []const events.Payload,
    events: []const events.Event = &.{},
    next: ?replicas.Replica,
    notice: notices.Notice = .{},
    /// Why the store did not keep it.
    failed: ?anyerror = null,
    /// The ledger as the store keeps it, read after a failure, and why that failed too.
    read: ?replicas.Replica = null,
    unread: ?anyerror = null,
    /// No change: the ledger is only read again, as asked (`Book.reload`).
    reload: bool = false,

    // unwraps: 2
    pub fn work(self: *Change) void {
        const found = self.found orelse {
            self.book.journal.?.append(self.arena.allocator(), self.events) catch |err| {
                logger.warn(module_name, "change not written to the journal: {t}", .{err});
                self.failed = err;
            };
            return;
        };
        if (self.next) |*next| {
            found.store.persist(self.arena.allocator(), next, self.payloads) catch |err| {
                logger.warn(module_name, "change not kept: {t}", .{err});
                self.failed = err;
            };
            if (self.failed == null) return;
        }
        self.read = found.store.load(found.gpa, self.book.replica.ledger.id) catch |err| blk: {
            logger.@"error"(module_name, "ledger not read again: {t}", .{err});
            self.unread = err;
            break :blk null;
        };
    }

    pub fn land(self: *Change) void {
        const book = self.book;
        if (self.next != null and self.failed == null) {
            book.pending = self.next;
            self.next = null;
            book.notice = self.notice;
            book.version +%= 1;
            book.said +%= 1;
            return book.answered(self.ticket, null);
        }
        const found = self.found orelse return book.answered(self.ticket, .rule("ledger.write.disk"));
        if (self.reload) return self.landReload();
        book.unread = self.unread != null;
        if (self.read) |fresh| {
            book.pending = fresh;
            self.read = null;
        }
        const failed = self.failed orelse return book.answered(self.ticket, if (self.unread) |err| book.refused(err) else self.settled());
        if (self.unread != null and unknown(failed)) book.doubt = Doubt.of(found.gpa, self.payloads) catch null;
        if (book.kept(found.gpa, self.arena.allocator(), failed, self.payloads) catch false) {
            book.notice = self.notice;
            return book.answered(self.ticket, null);
        }
        const why = if (self.unread) |err| book.refused(err) else null;
        // `ledger.changed` says the ledger was read again: when it was not, why not is said.
        if (failed == error.Changed) if (why) |known| return book.answered(self.ticket, known);
        book.answered(self.ticket, book.refused(failed));
    }

    /// `Book.settle`; the change is asked again when there is no memory to compare.
    fn settled(self: *Change) Refusal {
        return self.book.settle(self.arena.allocator()) catch again;
    }

    /// The ledger read takes the place of the one there was, which stays when it could not be read. What came of a change
    /// in doubt is said instead of the notice.
    fn landReload(self: *Change) void {
        const book = self.book;
        if (self.unread) |err| return book.answered(self.ticket, book.unloaded(err));
        book.pending = self.read;
        self.read = null;
        book.unread = false;
        if (book.doubt != null) return book.answered(self.ticket, self.settled());
        book.say(reloaded);
        book.answered(self.ticket, null);
    }

    pub fn deinit(self: *Change) void {
        if (self.next) |*next| next.deinit();
        if (self.read) |*fresh| fresh.deinit();
        self.arena.deinit();
    }
};

/// The journal was damaged from some change on: the book goes on without what came after.
pub const damaged = messages.text("shell.damaged");

/// Where the ledgers of the standalone mode are: opens the one chosen as a book.
pub const Library = struct {
    gpa: Allocator,
    io: Io,
    store: stores.LedgerStore,
    /// The same ledgers over a connection that only reads, where there is one: a ledger is opened through it, so that
    /// opening never waits for a change.
    reads: ?stores.LedgerStore = null,
    /// In the client mode, where the reports of these ledgers are computed.
    reports: ?@import("application/ports/report_facade.zig").ReportFacade = null,

    pub fn open(self: Library, id: Id) !Book {
        logger.trace(module_name, "book attaching", .{});
        const replica = try (self.reads orelse self.store).load(self.gpa, id);
        logger.debug(module_name, "book attached", .{});
        return Book.fromStore(self.gpa, self.io, self.store, replica);
    }
};

/// The store of the database, and the allocator the ledger read again goes to.
pub const Attached = struct { store: stores.LedgerStore, gpa: Allocator };

/// The ledger as a reading and what changed since: what was computed at one stamp is old at any other.
pub const Stamp = struct { reading: Id, version: u64 };

/// The change was decided on a ledger that is no longer the one kept.
const again: Refusal = .rule("ledger.write.again");
/// The change before, which seemed to fail, was kept.
const saved: Refusal = .rule("ledger.write.saved");
/// Another change is still on its way.
const busy: Refusal = .rule("ledger.write.busy");
/// The ledger chosen could not be opened from the database: the notice shown back at Escolher livro.
pub const unread = messages.text("shell.unread");
/// The ledger was read again, as asked.
const reloaded = messages.text("shell.reloaded");

/// A clock whose next stamp comes after every event applied.
fn clockAfter(replica: replicas.Replica) hlcs.Clock {
    return .{ .last = @bitCast(replica.last.hlc) };
}
