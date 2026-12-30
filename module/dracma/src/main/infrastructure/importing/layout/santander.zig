//! The statement of the account of Santander ("EXTRATO DE CONTA", since November 2026): the balances in a box at the
//! top, and the movements. A description of two lines moves the first above the day and the second under it.
const std = @import("std");
const Allocator = std.mem.Allocator;

const cells = @import("commons/pdf/cells.zig");
const Line = cells.Line;
const documents = @import("domain/importing/document.zig");
const Document = documents.Document;
const Money = @import("domain/shared/money.zig").Money;
const amount = @import("infrastructure/importing/bank/amount.zig");
const texts = @import("infrastructure/importing/bank/texts.zig");

/// Where the description and the value are.
const description: texts.Span = .{ .from = 100, .to = 400 };
const value_column: texts.Span = .{ .from = 400, .to = 490 };

pub fn accepts(a: Allocator, lines: []const Line) Allocator.Error!bool {
    return try texts.has(a, lines, "EXTRATO DE CONTA") and try texts.has(a, lines, "DETALHE DOS MOVIMENTOS");
}

/// The movements read so far, line by line; the list lives in the arena `a`.
const Movements = struct {
    a: Allocator,
    list: std.ArrayList(documents.ParsedLine) = .empty,
    /// The first line of a description of two, waiting for its movement; empty when there is none.
    above: []const u8 = "",
    /// The movement waiting for the second line of its description.
    under: ?usize = null,

    fn read(self: *Movements, line: Line) Allocator.Error!void {
        const first = line.first();
        if (texts.shaped(first.text, "00/00/0000")) return self.dated(line);
        const alone = line.cells.len == 1 and first.left >= description.from and first.left < description.to;
        if (alone) try self.part(first.text);
    }

    fn dated(self: *Movements, line: Line) Allocator.Error!void {
        const own = try texts.column(self.a, line, description);
        const value = try amount.of(self.a, try texts.column(self.a, line, value_column)) orelse return;
        const day = texts.day(line.first().text) orelse return;
        try self.list.append(self.a, .{ .date = day, .name = if (own.len == 0) self.above else own, .amount = value });
        self.under = if (own.len == 0) self.list.items.len - 1 else null;
        self.above = "";
    }

    fn part(self: *Movements, text: []const u8) Allocator.Error!void {
        const under = self.under orelse {
            self.above = text;
            return;
        };
        const taken = &self.list.items[under];
        taken.name = try texts.join(self.a, &.{ taken.name, text });
        self.under = null;
    }
};

/// The balances of the box at the top: what the movements add up to is the difference between them.
const Box = struct { opening: Money, closing: Money };

/// The balances in the line under "Saldo inicial".
fn boxOf(a: Allocator, lines: []const Line) Allocator.Error!?Box {
    for (lines, 1..) |line, next| {
        if (!std.mem.startsWith(u8, try line.text(a), "Saldo inicial")) continue;
        if (next == lines.len) break;
        const opening = try amount.of(a, lines[next].first().text) orelse return null;
        const closing = try amount.of(a, lines[next].last().text) orelse return null;
        return .{ .opening = opening, .closing = closing };
    }
    return null;
}

pub fn parse(a: Allocator, lines: []const Line) Allocator.Error!?Document {
    const period = try texts.after(a, lines, "Período: ") orelse return null;
    const from = texts.day(period) orelse return null;
    if (period.len < 13 or !std.mem.eql(u8, period[10..13], " a ")) return null;
    const to = texts.day(period[13..]) orelse return null;
    const box = try boxOf(a, lines) orelse return null;
    var movements: Movements = .{ .a = a };
    for (lines) |line| try movements.read(line);
    const account = if (try texts.after(a, lines, "Conta: ")) |number| try texts.accountEnd(a, number, ".") else null;
    const declared = box.closing.minus(box.opening);
    return .{ .issuer = .santander, .account = account, .from = from, .to = to, .declared = declared, .lines = movements.list.items };
}
