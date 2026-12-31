//! What Administração asks of its facade, as values: each is asked on the runner, and the screen acts on the answer
//! when it lands.
const Allocator = @import("std").mem.Allocator;

const health = @import("application/admin.zig").health;
const facades = @import("application/ports/admin_facade.zig");
const Facade = facades.AdminFacade;
const refusals = @import("domain/shared.zig").refusal;
const runners = @import("infrastructure/ui/shell/runner.zig");
const Ask = runners.Ask;

/// Where Administração asks: each question on the queue of the changes, but the health on the one of the reads, over its
/// own connection, where there is one. With no queue at all, it is asked at once.
pub const Lanes = struct {
    write: ?*runners.Runner = null,
    reads: ?*runners.Runner = null,
    reader: ?Facade = null,

    pub fn of(self: Lanes, request: Request, facade: Facade) struct { runner: ?*runners.Runner, facade: Facade } {
        const apart = request == .report and self.reads != null;
        if (!apart) return .{ .runner = self.write, .facade = facade };
        return .{ .runner = self.reads, .facade = self.reader orelse facade };
    }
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

// unwraps: 2
fn perform(facade: Facade, scratch: Allocator, args: Args) Reply {
    return switch (args.request) {
        .state => .{ .sudo = facade.state(scratch) },
        .enter => |found| .{ .sudo = facade.enter(scratch, found.password) },
        .report => .{ .report = facade.report(scratch) },
        .recount => .{ .recount = facade.recount(scratch) },
        // Asked only by the card of the code, shown where the facade makes them.
        .code => |found| .{ .code = facade.code_fn.?(facade.context, scratch, found.login) },
        // So is the pause, by its card.
        .pause => |found| .{ .pause = facade.reload_pause_fn.?(facade.context, scratch, found.seconds) },
        .leave => blk: {
            facade.leave();
            break :blk .done;
        },
    };
}

/// One `Request` at a time on a runner, and its answer until it is taken.
pub const Asking = Ask(Facade, Args, Reply, perform);
