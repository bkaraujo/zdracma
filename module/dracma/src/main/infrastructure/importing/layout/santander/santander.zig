//! The functions of `importing/layout/santander`; the types name the ones that are their methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const pdf = @import("commons/pdf.zig");
const documents = @import("domain/importing.zig").document;
const Document = documents.Document;
const amount = @import("infrastructure/importing/bank/amount.zig");
const texts = @import("infrastructure/importing/bank/texts.zig");
const types = @import("infrastructure/importing/layout/santander/types.zig");
const Box = types.Box;
const Movements = types.Movements;

/// Where the description and the value are.
const description: texts.Span = .{ .from = 100, .to = 400 };
const value_column: texts.Span = .{ .from = 400, .to = 490 };

pub fn accepts(a: Allocator, lines: []const pdf.Line) Allocator.Error!bool {
    return try texts.has(a, lines, "EXTRATO DE CONTA") and try texts.has(a, lines, "DETALHE DOS MOVIMENTOS");
}

pub fn read(self: *Movements, line: pdf.Line) Allocator.Error!void {
    const first = line.first();
    if (texts.shaped(first.text, "00/00/0000")) return dated(self, line);
    const alone = line.cells.len == 1 and first.left >= description.from and first.left < description.to;
    if (alone) try part(self, first.text);
}

fn dated(self: *Movements, line: pdf.Line) Allocator.Error!void {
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

/// The balances in the line under "Saldo inicial".
fn boxOf(a: Allocator, lines: []const pdf.Line) Allocator.Error!?Box {
    for (lines, 1..) |line, next| {
        if (!std.mem.startsWith(u8, try line.text(a), "Saldo inicial")) continue;
        if (next == lines.len) break;
        const opening = try amount.of(a, lines[next].first().text) orelse return null;
        const closing = try amount.of(a, lines[next].last().text) orelse return null;
        return .{ .opening = opening, .closing = closing };
    }
    return null;
}

pub fn parse(a: Allocator, lines: []const pdf.Line) Allocator.Error!?Document {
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
