//! The types of `screens/admin/requests`. The functions are in the other files of the directory; a type names the ones
//! that are its methods.
const facades = @import("application/admin.zig");
const Facade = facades.AdminFacade;
const health = @import("application/admin.zig").health;
const refusals = @import("domain/shared.zig").refusal;
const requests = @import("infrastructure/ui/screens/admin/requests/requests.zig");
const runners = @import("infrastructure/ui/shell.zig").runner;
const Ask = runners.Ask;

/// Where Administração asks: each question on the queue of the changes, but the health on the one of the reads, over its
/// own connection, where there is one. With no queue at all, it is asked at once.
pub const Lanes = struct {
    write: ?*runners.Runner = null,
    reads: ?*runners.Runner = null,
    reader: ?Facade = null,

    pub const of = requests.of;
};

/// One call to the facade and what it takes. `state`, `enter` and `leave` are of the administrator mode.
pub const Request = union(enum) {
    state,
    enter: struct { password: []const u8 },
    /// `asked` by Atualizar: a notice says it was read.
    report: struct { asked: bool },
    leave,
    /// A code of Criar usuário for the CPF.
    code: struct { login: []const u8 },
    /// The pause between two reloads (F5), as typed.
    pause: struct { seconds: []const u8 },
    /// The totals by month summed again.
    recount,
};

/// The answer to a `Request`: `state` and `enter` give `sudo`, `leave` gives `done`, the others one of their own.
pub const Reply = union(enum) {
    sudo: refusals.Outcome(facades.Sudo),
    report: refusals.Outcome(health.Report),
    done,
    code: refusals.Outcome(facades.Code),
    pause: refusals.Outcome(u32),
    recount: refusals.Outcome(@import("application/admin.zig").totals.Recount),
};

/// The question as `Ask` keeps it: a copy that comes back with the answer.
pub const Args = struct { request: Request };

/// One `Request` at a time on a runner, and its answer until it is taken.
pub const Asking = Ask(Facade, Args, Reply, requests.perform);
