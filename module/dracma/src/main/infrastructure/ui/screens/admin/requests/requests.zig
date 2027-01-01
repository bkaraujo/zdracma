//! The functions of `screens/admin/requests`; the types name the ones that are their methods.
const Allocator = @import("std").mem.Allocator;

const facades = @import("application/admin.zig");
const Facade = facades.AdminFacade;
const types = @import("infrastructure/ui/screens/admin/requests/types.zig");
const Args = types.Args;
const Lanes = types.Lanes;
const Reply = types.Reply;
const Request = types.Request;
const runners = @import("infrastructure/ui/shell.zig").runner;

pub fn of(self: Lanes, request: Request, facade: Facade) struct { runner: ?*runners.Runner, facade: Facade } {
    const apart = request == .report and self.reads != null;
    if (!apart) return .{ .runner = self.write, .facade = facade };
    return .{ .runner = self.reads, .facade = self.reader orelse facade };
}

// unwraps: 2
pub fn perform(facade: Facade, scratch: Allocator, args: Args) Reply {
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
