//! The monthly statement of Santander ("EXTRATO CONSOLIDADO INTELIGENTE", until October 2026). Only the movement of the
//! checking account is read, from under its header: a day opens the movements of that day; a movement starts a little left
//! of its column, what tells more of it stands in the column; the first "SALDO EM" is the initial balance, the next the
//! final, and ends it.
const std = @import("std");
const Allocator = std.mem.Allocator;

const cells = @import("commons/pdf/cells.zig");
const Cell = cells.Cell;
const Line = cells.Line;
const documents = @import("domain/importing/document.zig");
const Document = documents.Document;
const date = @import("domain/shared/date.zig");
const money = @import("domain/shared/money.zig");
const Money = money.Money;
const amount = @import("infrastructure/importing/bank/amount.zig");
const texts = @import("infrastructure/importing/bank/texts.zig");

/// In the header of the movement of the checking account: what comes before it is not read.
const header = "Nº Documento";
/// Where a movement, the lines under it, the values and the balances start; past `other`, no column of it.
const movement_left = 50;
const detail_left = 62;
const other_left = 75;
const values_left = 380;
const balances_left = 490;

/// The months as the statement writes its own, January first.
const month_names = [_][]const u8{
    "janeiro", "fevereiro", "março",    "abril",   "maio",     "junho",
    "julho",   "agosto",    "setembro", "outubro", "novembro", "dezembro",
};

pub fn accepts(a: Allocator, lines: []const Line) Allocator.Error!bool {
    return texts.has(a, lines, "EXTRATO CONSOLIDADO INTELIGENTE");
}

/// The movements read so far, line by line; the list lives in the arena `a`.
const Movements = struct {
    a: Allocator,
    /// The last day of the statement, which gives the year of a day written without it.
    last: date.Date,
    list: std.ArrayList(documents.ParsedLine) = .empty,
    opening: ?Money = null,
    closing: ?Money = null,
    /// The day of the movements that come next; null before the first.
    day: ?date.Date = null,

    /// False once the final balance was read.
    fn read(self: *Movements, line: Line) Allocator.Error!bool {
        var rest = line.cells;
        if (texts.dayOfYear(rest[0].text, self.last)) |day| {
            self.day = day;
            rest = rest[1..];
        }
        if (rest.len == 0) return true;
        if (rest[0].left < detail_left) {
            try self.movement(rest);
        } else if (rest[0].left < other_left) return self.detail(rest);
        return true;
    }

    fn movement(self: *Movements, rest: []const Cell) Allocator.Error!void {
        if (rest[0].left < movement_left) return;
        const day = self.day orelse return;
        const value = try valueOf(self.a, rest) orelse return;
        try self.list.append(self.a, .{ .date = day, .name = try texts.join(self.a, &.{rest[0].text}), .amount = value });
    }

    fn detail(self: *Movements, rest: []const Cell) Allocator.Error!bool {
        const text = rest[0].text;
        if (std.mem.startsWith(u8, text, "SALDO EM")) return self.balance(try amount.of(self.a, rest[rest.len - 1].text));
        if (rest.len == 1 and self.list.items.len > 0) {
            const taken = &self.list.items[self.list.items.len - 1];
            taken.name = try texts.join(self.a, &.{ taken.name, text });
        }
        return true;
    }

    fn balance(self: *Movements, value: ?Money) bool {
        if (self.opening == null) {
            self.opening = value;
            return true;
        }
        self.closing = value;
        return false;
    }
};

/// The first of a cell of two (value and balance), or that of a cell in the column of values.
fn valueOf(a: Allocator, rest: []const Cell) Allocator.Error!?Money {
    for (rest) |cell| {
        if (cell.left < values_left) continue;
        var parts = std.mem.tokenizeScalar(u8, cell.text, ' ');
        const first = parts.next() orelse continue;
        const two = parts.next() != null and parts.next() == null;
        if (two or cell.left < balances_left) return amount.of(a, first);
    }
    return null;
}

/// The month written as `outubro/2026`.
fn monthOf(a: Allocator, lines: []const Line) Allocator.Error!?date.YearMonth {
    for (month_names, 1..) |name, month| {
        const rest = try texts.after(a, lines, try std.mem.concat(a, u8, &.{ name, "/" })) orelse continue;
        if (rest.len < 4 or !texts.shaped(rest[0..4], "0000")) continue;
        const year = texts.number(u16, rest[0..4]);
        if (year > 0) return .{ .year = year, .month = @intCast(month) };
    }
    return null;
}

pub fn parse(a: Allocator, lines: []const Line) Allocator.Error!?Document {
    const month = try monthOf(a, lines) orelse return null;
    var movements: Movements = .{ .a = a, .last = date.last(month) };
    var inside = false;
    for (lines) |line| {
        if (std.mem.find(u8, try line.text(a), header) != null) {
            inside = true;
        } else if (inside and !try movements.read(line)) break;
    }
    const opening = movements.opening orelse return null;
    const closing = movements.closing orelse return null;
    return .{
        .issuer = .santander,
        .account = try accountOf(a, lines),
        .from = date.first(month),
        .to = date.last(month),
        .declared = closing.minus(opening),
        .lines = movements.list.items,
    };
}

/// A line that is the branch and the account: `0000 00.000000-0`.
fn accountOf(a: Allocator, lines: []const Line) Allocator.Error!?[4]u8 {
    for (lines) |line| {
        const text = try texts.plain(a, try line.text(a));
        if (texts.shaped(text, "0000 00.000000-0")) return texts.accountEnd(a, text[5..], ".-");
    }
    return null;
}
