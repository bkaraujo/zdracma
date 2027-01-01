//! The types of `shell/book`. The functions are in the other files of the directory; a type names the ones that are its
//! methods.
const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;

const stores = @import("application/ledger.zig");
const events = @import("domain/replication.zig").event;
const hlcs = @import("domain/replication.zig").hlc;
const replicas = @import("domain/replication.zig").replica;
const Refusal = @import("domain/shared.zig").refusal.Refusal;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const messages = @import("domain/shared.zig").messages;
const journals = @import("infrastructure/persistence.zig").journal;
const books = @import("infrastructure/ui/shell/book/book.zig");
const librarys = @import("infrastructure/ui/shell/book/library.zig");
const notices = @import("infrastructure/ui/shell/notices.zig");
const Runner = @import("infrastructure/ui/shell/runner.zig").Runner;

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

    pub const open = books.open;
    pub const attach = books.attach;
    pub const close = books.close;
    pub const ledger = books.ledger;
    pub const stamp = books.stamp;
    pub const renew = books.renew;
    pub const port = books.port;
    pub const write = books.write;
    pub const kept = books.kept;
    pub const settle = books.settle;
    pub const holds = books.holds;
    pub const deferred = books.deferred;
    pub const draft = books.draft;
    pub const writing = books.writing;
    pub const reload = books.reload;
    pub const take = books.take;
    pub const answered = books.answered;
    pub const apply = books.apply;
    pub const headed = books.headed;
    pub const keep = books.keep;
    pub const refused = books.refused;
    pub const unloaded = books.unloaded;
    pub const say = books.say;
};

/// What was written to a draft, in an arena of its own.
pub const Record = struct { arena: Allocator, list: *std.ArrayList(events.Payload) };

/// How a change sent ended.
pub const Answer = struct { ticket: u32, refusal: ?Refusal };

/// The payloads of a change the store may or may not have kept, in an arena of its own.
pub const Doubt = struct {
    arena: std.heap.ArenaAllocator,
    payloads: []const events.Payload,

    pub const of = books.of;
};

/// A change on its way to the store. `next` is the ledger with it; none when the ledger has to be read first.
pub const Change = struct {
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

    pub const work = books.work;
    pub const land = books.land;
    pub const deinit = books.deinit;
};

/// Where the ledgers of the standalone mode are: opens the one chosen as a book.
pub const Library = struct {
    gpa: Allocator,
    io: Io,
    store: stores.LedgerStore,
    /// The same ledgers over a connection that only reads, where there is one: a ledger is opened through it, so that
    /// opening never waits for a change.
    reads: ?stores.LedgerStore = null,
    /// In the client mode, where the reports of these ledgers are computed.
    reports: ?@import("application/screens.zig").ReportFacade = null,

    pub const open = librarys.open;
};

/// The store of the database, and the allocator the ledger read again goes to.
pub const Attached = struct { store: stores.LedgerStore, gpa: Allocator };

/// The ledger as a reading and what changed since: what was computed at one stamp is old at any other.
pub const Stamp = struct { reading: Id, version: u64 };

/// The ledger chosen could not be opened from the database: the notice shown back at Escolher livro.
pub const unread = messages.text("shell.unread");
