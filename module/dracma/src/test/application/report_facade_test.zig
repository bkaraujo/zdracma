//! The reports of the standalone mode: each one computed on the part it reads is the one computed on the ledger whole,
//! the screens of totals read no transaction, and what fails is said.
const std = @import("std");
const equal = std.testing.expectEqual;
const equalText = std.testing.expectEqualStrings;
const gpa = std.testing.allocator;

const LedgerParts = @import("application/ports/ledger_parts.zig").LedgerParts;
const Part = @import("application/ports/shared_ledger.zig").Part;
const replicas = @import("domain/replication/replica.zig");
const Id = @import("domain/shared/id.zig").Id;
const LocalReportFacade = @import("infrastructure/ui/screens/facade/local/local_report_facade.zig").LocalReportFacade;
const memory = @import("memory_access.zig");

/// The ledger `whole`, read in parts.
const Memory = struct {
    whole: *const replicas.Replica,
    fail: ?anyerror = null,
    /// How many transactions the last part had.
    transactions: usize = 0,

    fn parts(self: *Memory) LedgerParts {
        return .{ .context = self, .read_fn = read };
    }

    fn read(context: *anyopaque, arena: std.mem.Allocator, id: Id, part: Part) anyerror!replicas.Replica {
        const self: *Memory = @ptrCast(@alignCast(context));
        if (self.fail) |err| return err;
        const snapshot = @import("domain/replication/snapshot.zig");
        var replica = try snapshot.restore(arena, id, try snapshot.state(arena, self.whole));

        const memory_parts = @import("../infrastructure/http/memory_parts.zig");
        try memory_parts.cut(&replica, part);
        self.transactions = replica.ledger.transactions.all().len;
        return replica;
    }
};

const today: @import("domain/shared/date.zig").Date = .{ .year = 2026, .month = 12, .day = 30 };

test "each report read in part is the one of the ledger whole" {
    const apis = @import("../infrastructure/http/api.zig");
    var api: apis.Api = undefined;
    try api.init();
    defer api.deinit();
    const sessions = @import("infrastructure/http/server/sessions.zig");
    const opened = try api.open.open(.of(memory.bruno, .{ .login = "x", .name = "X" }, sessions.nowMs(api.open.io)));

    const fixture = @import("../infrastructure/http/screens_fixture.zig");
    try fixture.seed(&api, try api.allocator().dupe(u8, &opened));

    const whole = &api.memory.kept.?;
    var kept: Memory = .{ .whole = whole };
    var local: LocalReportFacade = .{ .use_case = .{ .parts = kept.parts() } };

    const reports = @import("application/usecases/screen_reports_use_case.zig");
    const requests = [_]reports.Request{
        .{ .home = .{ .today = today, .span = 6 } },
        .{ .evolution = .{ .year = 2026, .today = today, .planned = true } },
        .{ .value = .{ .year = 2026, .today = today, .account = fixture.moradia, .column = 11, .planned = true } },
        .{ .value = .{ .year = 2026, .today = today, .account = null, .column = 11, .planned = true } },
        .{ .net_worth = .{ .year = 2026, .today = today } },
        .{ .memory = .{ .year = 2026, .today = today, .account = fixture.nubank, .column = 11 } },
        .{ .budget = .{ .year = 2026, .today = today } },
        .{ .statement = .{ .month = .{ .year = 2026, .month = 12 }, .show = .both } },
        .{ .installments = .{ .year = 2026, .month = 12 } },
        .{ .chart = today },
        .projects,
        .{ .project = fixture.cozinha },
        .{ .entry = fixture.imported },
    };
    for (requests) |request| {
        const here = try reports.answer(&whole.ledger, api.allocator(), request);
        const answer = local.facade().read(api.allocator(), memory.casa, .{ .request = request });
        try std.testing.expectEqualDeep(here, answer.report);
        switch (request) {
            // Only the totals by month.
            .evolution, .net_worth, .budget => try equal(0, kept.transactions),
            .entry => try equal(1, kept.transactions),
            else => {},
        }
    }
}

test "a session that fell is expired, and any other failure refused and logged" {
    var whole = try replicas.Replica.init(gpa, memory.casa, .{ @splat(11), @splat(12), @splat(13), @splat(14), @splat(15) });
    defer whole.deinit();
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var kept: Memory = .{ .whole = &whole, .fail = error.Expired };
    var local: LocalReportFacade = .{ .use_case = .{ .parts = kept.parts() } };

    try equal(.expired, std.meta.activeTag(local.facade().read(arena.allocator(), memory.casa, .{ .request = .projects })));
    kept.fail = error.Postgres;
    try equalText("storage.unavailable", local.facade().read(arena.allocator(), memory.casa, .{ .request = .projects }).refused.key);
}
