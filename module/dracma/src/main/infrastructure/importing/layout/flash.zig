//! The statement of the benefit card of Flash, a CSV: a line per movement, the latest first, each with the balance after
//! it.
const std = @import("std");
const Allocator = std.mem.Allocator;

const documents = @import("domain/importing/document.zig");
const Document = documents.Document;
const date = @import("domain/shared/date.zig");
const money = @import("domain/shared/money.zig");

/// The first line of the file, by which it is known.
pub const header = "Data,Hora,Movimentação,Valor,Meio de Pagamento,Saldo";
/// A movement and the balance after it.
const Row = struct { line: documents.ParsedLine, balance: money.Money };

pub fn accepts(text: []const u8) bool {
    return std.mem.startsWith(u8, std.mem.trimStart(u8, text, " \r\n\t"), header);
}

/// Null when a line is out of shape, or there is none.
pub fn parse(a: Allocator, text: []const u8) Allocator.Error!?Document {
    var rows = std.mem.tokenizeAny(u8, text, "\r\n");
    _ = rows.next();
    var lines: std.ArrayList(documents.ParsedLine) = .empty;
    var newest: money.Money = .zero;
    var oldest: money.Money = .zero;
    var range: ?[2]date.Date = null;
    while (rows.next()) |row| {
        if (std.mem.trim(u8, row, " \t").len == 0) continue;
        const found = try rowOf(a, row) orelse return null;
        try lines.append(a, found.line);
        if (lines.items.len == 1) newest = found.balance;
        oldest = found.balance.minus(found.line.amount);
        range = widened(range, found.line.date);
    }
    const days = range orelse return null;
    return .{ .issuer = .flash, .from = days[0], .to = days[1], .declared = newest.minus(oldest), .lines = lines.items };
}

fn widened(range: ?[2]date.Date, day: date.Date) [2]date.Date {
    var result = range orelse return .{ day, day };
    if (date.order(day, result[0]) == .lt) result[0] = day;
    if (date.order(day, result[1]) == .gt) result[1] = day;
    return result;
}

fn rowOf(a: Allocator, row: []const u8) Allocator.Error!?Row {
    const fields = try fieldsOf(a, row);
    if (fields.len != 6) return null;

    const texts = @import("infrastructure/importing/bank/texts.zig");
    const day = texts.day(fields[0]) orelse return null;

    const amount = @import("infrastructure/importing/bank/amount.zig");
    const value = try amount.of(a, fields[3]) orelse return null;
    const balance = try amount.of(a, fields[5]) orelse return null;
    return .{ .line = .{ .date = day, .name = try texts.join(a, &.{fields[2]}), .amount = value }, .balance = balance };
}

/// Apart by commas; a field in quotes may have commas.
fn fieldsOf(a: Allocator, row: []const u8) Allocator.Error![]const []const u8 {
    var fields: std.ArrayList([]const u8) = .empty;
    var field: std.ArrayList(u8) = .empty;
    var quoted = false;
    for (row) |c| {
        if (c == '"') {
            quoted = !quoted;
        } else if (c == ',' and !quoted) {
            try fields.append(a, try field.toOwnedSlice(a));
        } else try field.append(a, c);
    }
    try fields.append(a, field.items);
    return fields.items;
}
