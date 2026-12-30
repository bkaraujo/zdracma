//! The statement of the account of Sicoob: a line per movement, its day (`dd/mm`), history and value, and under it what
//! tells more; the value and its sign may fall in lines of their own. "SALDO ANTERIOR" is the initial balance, the last
//! "SALDO DO DIA" the final.
const std = @import("std");
const Allocator = std.mem.Allocator;

const cells = @import("commons/pdf/cells.zig");
const Line = cells.Line;
const documents = @import("domain/importing/document.zig");
const Document = documents.Document;
const date = @import("domain/shared/date.zig");
const Money = @import("domain/shared/money.zig").Money;
const texts = @import("infrastructure/importing/bank/texts.zig");
const sicoob_entries = @import("infrastructure/importing/layout/sicoob_entries.zig");
const Entry = sicoob_entries.Entry;

pub fn accepts(a: Allocator, lines: []const Line) Allocator.Error!bool {
    return try texts.has(a, lines, "SICOOB") and try texts.has(a, lines, "EXTRATO CONTA CORRENTE");
}

/// The balances of the statement; null while their line was not found.
const Balances = struct { opening: ?Money = null, closing: ?Money = null };

pub fn parse(a: Allocator, lines: []const Line) Allocator.Error!?Document {
    const period = try texts.after(a, lines, "PERÍODO: ") orelse return null;
    const from = texts.day(period) orelse return null;
    const to = lastDay(period) orelse return null;
    var balances: Balances = .{};
    var movements: std.ArrayList(documents.ParsedLine) = .empty;
    for (try sicoob_entries.read(a, lines, to)) |entry| {
        const value = try entry.amount(a) orelse continue;
        if (std.mem.startsWith(u8, entry.history, "SALDO BLOQ")) continue;
        if (std.mem.startsWith(u8, entry.history, "SALDO ANTERIOR")) {
            balances.opening = value;
        } else if (std.mem.startsWith(u8, entry.history, "SALDO DO DIA")) {
            balances.closing = value;
        } else try movements.append(a, .{ .date = entry.day, .name = try nameOf(a, entry), .amount = value });
    }
    const declared = declaredOf(balances, movements.items.len) orelse return null;
    const account = if (try texts.after(a, lines, "CONTA: ")) |number| try texts.accountEnd(a, number, ".-") else null;
    return .{ .issuer = .sicoob, .account = account, .from = from, .to = to, .declared = declared, .lines = movements.items };
}

/// What the movements add up to: without the balance of the last day, only no movement is right.
fn declaredOf(balances: Balances, movements: usize) ?Money {
    const opening = balances.opening orelse return null;
    if (balances.closing == null and movements > 0) return null;
    return (balances.closing orelse opening).minus(opening);
}

/// The day after ` - `.
fn lastDay(period: []const u8) ?date.Date {
    if (period.len < 13 or !std.mem.eql(u8, period[10..13], " - ")) return null;
    return texts.day(period[13..]);
}

/// The history and the lines under it that name someone: not the document, nor a number.
fn nameOf(a: Allocator, entry: Entry) Allocator.Error![]const u8 {
    var parts: std.ArrayList([]const u8) = .empty;
    try parts.append(a, entry.history);
    for (entry.details.items) |detail| {
        if (hasLetter(detail) and !std.mem.startsWith(u8, detail, "DOC.:")) try parts.append(a, detail);
    }
    return texts.join(a, parts.items);
}

fn hasLetter(text: []const u8) bool {
    for (text) |c| {
        // What is not ASCII is an accented letter here.
        if (std.ascii.isAlphabetic(c) or c >= 0x80) return true;
    }
    return false;
}
