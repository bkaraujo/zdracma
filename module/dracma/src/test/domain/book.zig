//! A ledger under test: decides and writes, keeping the last refusal.
const std = @import("std");
const Allocator = std.mem.Allocator;

const date = @import("commons/time.zig").date;
const ledgers = @import("domain/ledger.zig");
const creation = @import("domain/ledger.zig").transaction.creation;
const edition = @import("domain/ledger.zig").transaction.update;
const model = @import("domain/ledger.zig").transaction;
pub const Leg = model.Leg;
const reversal = @import("domain/ledger.zig").transaction.reversal;
const ids = @import("domain/shared.zig").id;
pub const Id = ids.Id;
const refusal = @import("domain/shared.zig").refusal;
const fixture = @import("fixture.zig");

pub const Book = struct {
    ledger: ledgers.Ledger,
    arena: std.heap.ArenaAllocator,
    counter: u32 = 0,
    last: ?refusal.Refusal = null,

    pub fn init(gpa: Allocator) !Book {
        return .{ .ledger = try fixture.ledger(gpa), .arena = .init(gpa) };
    }

    pub fn deinit(self: *Book) void {
        self.arena.deinit();
        self.ledger.deinit();
    }

    pub fn scratch(self: *Book) Allocator {
        return self.arena.allocator();
    }

    pub fn source(self: *Book) ids.Source {
        return .{ .sequence = &self.counter };
    }

    pub fn apply(self: *Book, outcome: refusal.Outcome(model.Transaction)) !?[]const u8 {
        switch (outcome) {
            .done => |transaction| try self.ledger.transactions.put(transaction),
            .refused => |refused| {
                self.last = refused;
                return refused.key;
            },
        }
        return null;
    }

    pub fn create(self: *Book, spec: creation.CreateSpec) !?[]const u8 {
        return self.apply(try creation.create(&self.ledger, self.scratch(), spec));
    }

    /// A transaction with a fresh id, described "Compra".
    pub fn draft(self: *Book, day: date.Date, legs: []const Leg) !creation.CreateSpec {
        return .{ .id = self.source().next(), .description = "Compra", .date = day, .legs = try self.scratch().dupe(Leg, legs), .source = self.source() };
    }

    pub fn update(self: *Book, id: Id, legs: []const Leg) !?[]const u8 {
        const stored = self.get(id);
        return self.send(.{
            .id = id,
            .description = stored.description,
            .note = stored.note,
            .realized = stored.realized,
            .legs = legs,
            .source = self.source(),
        });
    }

    pub fn send(self: *Book, sent: edition.UpdateSpec) !?[]const u8 {
        return self.apply(try edition.update(&self.ledger, self.scratch(), sent));
    }

    pub fn resend(self: *Book, id: Id, installment: u16, amount: i64) !?[]const u8 {
        return self.apply(try edition.updateInstallment(&self.ledger, self.scratch(), .{ .id = id, .installment = installment, .amount = .of(amount) }));
    }

    pub fn reverse(self: *Book, id: Id, days: []const reversal.Day, refunds: []const reversal.Refund) !?[]const u8 {
        return self.apply(try reversal.reverse(&self.ledger, self.scratch(), .{ .id = id, .days = days, .refunds = refunds, .source = self.source() }));
    }

    pub fn delete(self: *Book, id: Id) ?[]const u8 {
        switch (creation.delete(&self.ledger, id)) {
            .done => |gone| self.ledger.transactions.remove(gone),
            .refused => |refused| {
                self.last = refused;
                return refused.key;
            },
        }
        return null;
    }

    pub fn get(self: *Book, id: Id) model.Transaction {
        return self.ledger.transactions.find(id).?.*;
    }

    /// Buys `total` on the card in installments, to the market.
    pub fn buy(self: *Book, total: i64, plan: creation.Plan, day: date.Date) !Id {
        var bought = try self.draft(day, &.{ out(fixture.card, total), in(fixture.market, total) });
        bought.plan = plan;
        try std.testing.expectEqual(@as(?[]const u8, null), try self.create(bought));
        return bought.id;
    }

    /// Pays `total` at once from the bank to the market.
    pub fn pay(self: *Book, total: i64, day: date.Date) !Id {
        const paid = try self.draft(day, &.{ out(fixture.bank_a, total), in(fixture.market, total) });
        try std.testing.expectEqual(@as(?[]const u8, null), try self.create(paid));
        return paid.id;
    }
};

pub fn out(account: Id, amount: i64) Leg {
    return .{ .id = fixture.id(900), .account = account, .direction = .outgoing, .amount = .of(amount) };
}

pub fn in(account: Id, amount: i64) Leg {
    return .{ .id = fixture.id(901), .account = account, .direction = .incoming, .amount = .of(amount) };
}

/// `leg` with installment, and maybe the due day.
pub fn numbered(leg: Leg, installment: u16, due: ?date.Date) Leg {
    var result = leg;
    result.installment = installment;
    result.due = due;
    return result;
}

pub fn item(leg: Leg, memo: []const u8) Leg {
    var result = leg;
    result.memo = memo;
    return result;
}

pub fn d(year: u16, month: u8, day: u8) date.Date {
    return .{ .year = year, .month = month, .day = day };
}

pub fn expectKey(expected: []const u8, actual: ?[]const u8) !void {
    try std.testing.expectEqualStrings(expected, actual orelse return error.Written);
}

pub fn expectDone(actual: ?[]const u8) !void {
    try std.testing.expectEqualStrings("", actual orelse "");
}
