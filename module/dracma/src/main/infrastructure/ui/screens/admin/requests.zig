//! What Administração asks of its facade, as values: each is asked on the runner, and the screen acts on the answer
//! when it lands.
const Allocator = @import("std").mem.Allocator;

const health = @import("domain/admin/health.zig");
const refusals = @import("domain/shared/refusal.zig");
const facades = @import("infrastructure/ui/screens/facade/admin_facade.zig");
const Facade = facades.AdminFacade;
const Ask = @import("infrastructure/ui/shell/runner.zig").Ask;

pub const Request = union(enum) {
    state,
    enter: struct { password: []const u8 },
    /// `asked` by Atualizar: a notice says it was read.
    report: struct { asked: bool },
    leave,
};

pub const Reply = union(enum) {
    sudo: refusals.Outcome(facades.Sudo),
    report: refusals.Outcome(health.Report),
    done,
};

pub const Args = struct { request: Request };

fn perform(facade: Facade, scratch: Allocator, args: Args) Reply {
    return switch (args.request) {
        .state => .{ .sudo = facade.state(scratch) },
        .enter => |found| .{ .sudo = facade.enter(scratch, found.password) },
        .report => .{ .report = facade.report(scratch) },
        .leave => blk: {
            facade.leave();
            break :blk .done;
        },
    };
}

pub const Asking = Ask(Facade, Args, Reply, perform);
