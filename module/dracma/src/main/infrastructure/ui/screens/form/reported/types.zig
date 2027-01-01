//! The types of `screens/form/reported`. The functions are in the other files of the directory; a type names the ones
//! that are its methods.
const std = @import("std");

const facades = @import("application/screens.zig");
const Id = @import("domain/shared.zig").id.Id;
const reported = @import("infrastructure/ui/screens/form/reported/reported.zig");
const books = @import("infrastructure/ui/shell.zig").book;
const runners = @import("infrastructure/ui/shell.zig").runner;

/// Where the reports of the client and standalone modes come from, and the queue they are asked on (none: at once).
pub const Source = struct { facade: facades.ReportFacade, runner: ?*runners.Runner = null };

/// What a report depends on; `visit` is which opening of the screen it was asked at.
pub const Key = struct {
    ledger: Id,
    book: books.Stamp,
    visit: u32,
    request: facades.Request,

    pub const same = reported.same;
};

/// A question to the server: of which ledger, and the report asked.
pub const Args = struct { ledger: Id, asked: facades.Asked };

/// The report asked of the facade through the runner, answered by `perform`.
const Asking = runners.Ask(facades.ReportFacade, Args, facades.Answer, reported.perform);

/// What there is to draw: the report, that it is on its way, or that it could not be read (the notice said why).
pub const Found = union(enum) { ready: *const facades.Report, loading, failed };

/// One report of a screen, kept until what it depends on (`Key`) changes. What `get` gives points into it.
pub const Reported = struct {
    /// Where `value` lives; emptied when another report takes its place.
    arena: std.heap.ArenaAllocator,
    /// What `value` is of; none while there is none.
    held: ?Key = null,
    value: facades.Report = undefined,
    /// What was last asked of the server.
    asked: ?Key = null,
    asking: Asking,

    pub const init = reported.init;
    pub const deinit = reported.deinit;
    pub const get = reported.get;
};
