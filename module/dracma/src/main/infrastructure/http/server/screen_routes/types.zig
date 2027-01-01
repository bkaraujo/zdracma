// imports: 14
//! The types of `server/screen_routes`. The functions are in the other files of the directory; a type names the ones
//! that are its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const access = @import("application/access.zig");
const planning = @import("application/budget.zig").planning;
const drawers = @import("application/entries.zig").drawer;
const shared = @import("application/ledger.zig");
const Loaded = shared.Loaded;
const http = @import("commons/protocol/http.zig");
const date = @import("commons/time.zig").date;
const events = @import("domain/replication.zig").event;
const replicas = @import("domain/replication.zig").replica;
const ids = @import("domain/shared.zig").id;
const backends = @import("infrastructure/http/server/backend.zig");
const screen_routes = @import("infrastructure/http/server/screen_routes/screen_routes.zig");
const entry_wire = @import("infrastructure/http/wire.zig").entry;
const import_wire = @import("infrastructure/http/wire.zig").import;

/// What the routes of the screens share: the context of their handlers.
pub const ScreenRoutes = struct {
    backend: backends.Backend,
    io: std.Io,
    /// The device the server stamps the events of the changes as.
    device: ids.Id,
    /// The ledger the reads show, when a change just kept has it in memory (`kept_views.zig`); none, it is read.
    given: ?*Loaded = null,

    pub const register = screen_routes.register;
};

/// The ledger of the route, read in a transaction of its own, for an actor that may `need` it; or the answer that it
/// may not.
pub const Opened = union(enum) { answer: http.Response, ledger: Begun };

/// A transaction begun and the ledger read in it: whoever takes it ends the unit.
pub const Begun = struct { unit: backends.Unit, loaded: Loaded };

/// The ledger whole, or only what a screen shows of it.
pub const What = union(enum) { whole, part: shared.Part };

/// The ledger of the route, for one that only reads it: the transaction is over and its connection back in the pool
/// before anything is worked out. The route never closes it: one read here goes with the arena of the request, and one
/// lent by the change that has it in memory is still of the others.
pub const Viewed = union(enum) { answer: http.Response, ledger: *Loaded };

/// The ledger of the route and the actor that may `need` it, with nothing read; or the answer that it may not.
pub const Allowed = union(enum) { answer: http.Response, may: May };

/// Who may do what the route needs, and in which ledger.
pub const May = struct { ledger: ids.Id, actor: access.Actor };

/// What a write of Orçamento asks: a cell, the year before copied, the year cleared.
pub const BudgetAsked = union(enum) { cell: planning.Cell, copy: u16, clear: u16 };

/// The document of the file sent, read only for who may write in the ledger; or the answer that it can't be.
/// An ordinary request on a thread of the shared pool: only the reading of the file holds it, with no connection of the
/// database (measured on 24/12/2026: 1.5 s for a CSV of 10 MiB), so it has no limit of threads of its own
/// (`docs/features/importacao.md`).
pub const Read = union(enum) { answer: http.Response, document: struct { may: May, asked: ImportAsked } };

/// A file to import: what was read of it, and the message it came in, with the account and the choices.
pub const ImportAsked = struct { document: @import("domain/importing.zig").document.Document, file: import_wire.ImportFile };

/// What is asked of a prefix of the import.
pub const PrefixAsked = union(enum) {
    create: @import("domain/importing.zig").rule.Spec,
    change: @import("domain/importing.zig").rule.Spec,
    delete: ids.Id,
};

/// What a write asks of the use case of changes.
pub const Asked = union(enum) {
    create: @import("domain/ledger.zig").transaction.creation.CreateSpec,
    delete: ids.Id,
    account_create: @import("domain/ledger.zig").chart.edit.CreateSpec,
    account_change: @import("domain/ledger.zig").chart.edit.UpdateSpec,
    account_freeze: struct { ids.Id, bool },
    account_delete: @import("domain/ledger.zig").chart.removal.Deletion,
    project_save: struct { id: ids.Id, name: []const u8, group: ?ids.Id },
    project_archive: struct { ids.Id, ?date.Date },
    group_save: struct { ids.Id, []const u8 },
    item_save: struct { spec: @import("domain/projects.zig").item.Spec, new: bool },
    budget: BudgetAsked,
    import_lines: ImportAsked,
    prefix: PrefixAsked,
    retry: ids.Id,
    discard: ids.Id,
    drawer: DrawerAsked,
};

/// What the drawer asks, over the version of the ledger it read.
pub const DrawerAsked = struct { version: u64, source: ids.Source, does: union(enum) { edit: drawers.Edit, reversal: Undoing } };

/// A reversal to make, or one to take back (`body.undo`), in the transaction `id`.
pub const Undoing = struct { id: ids.Id, body: entry_wire.EntryReversal };

/// The ledger read for the request, as the port of the use case of changes: what it writes is stamped as events of the
/// server and applied, as a change a client sends (`application/replication.zig: change`), and kept for `SharedLedger.keep`.
pub const Book = struct {
    replica: *replicas.Replica,
    io: std.Io,
    device: ids.Id,
    arena: Allocator,
    written: std.ArrayList(events.Payload) = .empty,

    pub const port = screen_routes.port;
};
