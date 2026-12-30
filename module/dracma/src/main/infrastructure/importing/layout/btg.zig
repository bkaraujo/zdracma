//! The statement of the account of BTG Pactual: a line per movement; after those of a day, its balance ("Saldo
//! Diário"), which takes the yield of the account that no line shows. A cell of two lines moves its first line above the
//! movement, which takes it.
const std = @import("std");
const Allocator = std.mem.Allocator;

const cells = @import("commons/pdf/cells.zig");
const Line = cells.Line;
const documents = @import("domain/importing/document.zig");
const Document = documents.Document;
const date = @import("domain/shared/date.zig");
const messages = @import("domain/shared/messages.zig");
const money = @import("domain/shared/money.zig");
const Money = money.Money;
const amount = @import("infrastructure/importing/bank/amount.zig");
const texts = @import("infrastructure/importing/bank/texts.zig");

/// The name of the line of the yield of the account.
pub const yield_name = messages.text("import.yield_name");
/// The description of the line that brings the balance of a day: it is no movement.
const balance_name = "Saldo Diário";
/// Where the columns of the transaction, of the description and of the value start.
const transaction: texts.Span = .{ .from = 170, .to = 295 };
const description: texts.Span = .{ .from = 295, .to = 500 };
const value_column: texts.Span = .{ .from = 500 };

pub fn accepts(a: Allocator, lines: []const Line) Allocator.Error!bool {
    return try texts.has(a, lines, "Extrato de conta corrente") and try texts.has(a, lines, "BTG Pactual");
}

/// The movements read so far, line by line; the list lives in the arena `a`.
const Movements = struct {
    a: Allocator,
    list: std.ArrayList(documents.ParsedLine) = .empty,
    /// The balance before the first movement, worked out at the first balance of a day; null until then.
    opening: ?Money = null,
    balance: Money = .zero,
    /// What moved since the last balance.
    moved: Money = .zero,
    /// The line before, when it has no day: the first line of a cell of two.
    above: ?Line = null,

    fn read(self: *Movements, line: Line) Allocator.Error!void {
        const day = whenOf(line.first().text) orelse {
            self.above = line;
            return;
        };
        const above = self.above;
        self.above = null;
        const value = try amount.of(self.a, try texts.column(self.a, line, value_column)) orelse return;
        const what = try self.either(line, above, transaction);
        const about = try self.either(line, above, description);
        if (std.mem.eql(u8, about, balance_name)) return self.closeDay(day, value);
        try self.list.append(self.a, .{ .date = day, .name = try texts.join(self.a, &.{ what, about }), .amount = value });
        self.moved = self.moved.plus(value);
    }

    /// The text of the column in the line, or else in the one above it.
    fn either(self: *Movements, line: Line, above: ?Line, span: texts.Span) Allocator.Error![]const u8 {
        const own = try texts.column(self.a, line, span);
        return if (own.len > 0) own else texts.column(self.a, above, span);
    }

    /// What the balance has more than the one before it and the movements is the yield.
    fn closeDay(self: *Movements, day: date.Date, value: Money) Allocator.Error!void {
        if (self.opening == null) {
            self.opening = value.minus(self.moved);
        } else {
            const yield = value.minus(self.balance).minus(self.moved);
            if (!yield.isZero()) try self.list.append(self.a, .{ .date = day, .name = yield_name, .amount = yield });
        }
        self.balance = value;
        self.moved = .zero;
    }
};

/// `dd/mm/aaaa 00h00`.
fn whenOf(text: []const u8) ?date.Date {
    if (text.len != 16 or !texts.shaped(text[10..], " 00h00")) return null;
    return texts.day(text);
}

pub fn parse(a: Allocator, lines: []const Line) Allocator.Error!?Document {
    const period = try texts.after(a, lines, "Período do ") orelse return null;
    const from = texts.day(period) orelse return null;
    const to = lastDay(period) orelse return null;
    var movements: Movements = .{ .a = a };
    for (lines) |line| try movements.read(line);
    // The balance at the top closes the last day; without a balance of a day there is no total.
    if (movements.opening != null) {
        if (try finalBalance(a, lines)) |value| try movements.closeDay(to, value);
    }
    // Without the balance of a day nothing tells what the movements add up to.
    if (movements.opening == null and movements.list.items.len > 0) return null;
    const declared = movements.balance.minus(movements.opening orelse .zero);
    const account = if (try texts.after(a, lines, "Conta: ")) |number| try texts.accountEnd(a, number, "-") else null;
    return .{ .issuer = .btg, .account = account, .from = from, .to = to, .declared = declared, .lines = movements.list.items };
}

/// The day after ` a `.
fn lastDay(period: []const u8) ?date.Date {
    if (period.len < 13 or !std.mem.eql(u8, period[10..13], " a ")) return null;
    return texts.day(period[13..]);
}

fn finalBalance(a: Allocator, lines: []const Line) Allocator.Error!?Money {
    const found = try texts.after(a, lines, "Saldo final ") orelse try texts.after(a, lines, "Saldo atual ") orelse return null;
    // The sign, `R$` and the figures: up to the second space at most.
    const end = std.mem.findScalarPos(u8, found, @min(found.len, 4), ' ') orelse found.len;
    return amount.of(a, found[0..end]);
}
