//! What the invoices of cards share: the detail in two columns side by side, the month of each installment and the days
//! of the cycle.
const std = @import("std");
const Allocator = std.mem.Allocator;

const cells = @import("commons/pdf/cells.zig");
const Line = cells.Line;
const documents = @import("domain/importing/document.zig");
const date = @import("domain/shared/date.zig");
const money = @import("domain/shared/money.zig");

/// Where the right column starts, and how far it is from the left one.
pub const Columns = struct { right: i32, offset: i32 };

/// The cells of each column as lines of their own, those of the right one moved onto the left. All of the left come first.
pub fn halves(a: Allocator, lines: []const Line, columns: Columns) Allocator.Error![2][]const Line {
    var left: std.ArrayList(Line) = .empty;
    var right: std.ArrayList(Line) = .empty;
    for (lines) |line| {
        var at: usize = 0;
        while (at < line.cells.len and line.cells[at].left < columns.right) at += 1;
        if (at > 0) try left.append(a, .{ .cells = line.cells[0..at] });
        if (at == line.cells.len) continue;
        const moved = try a.dupe(cells.Cell, line.cells[at..]);
        for (moved) |*cell| cell.left -= columns.offset;
        try right.append(a, .{ .cells = moved });
    }
    return .{ left.items, right.items };
}

/// `purchase` is the day written on the line, without a year; the installment `number` falls as many months later as
/// installments came before it, a year less while that is after the closing. An installment brought forward is written
/// with the day it was brought forward, which it keeps: it cannot fall before it.
pub fn fallsOn(purchase: date.Date, number: u8, closing: date.Date) date.Date {
    var found = date.addMonths(purchase, @as(i32, @max(number, 1)) - 1);
    while (date.order(found, closing) == .gt) found = date.addMonths(found, -12);
    return if (date.order(found, purchase) == .lt) purchase else found;
}

/// The number of an installment in `02/10`; one when `text` is not it.
pub fn installment(text: []const u8) u8 {
    const texts = @import("infrastructure/importing/bank/texts.zig");
    if (!texts.shaped(text, "00/00")) return 1;
    return texts.number(u8, text[0..2]);
}

/// What an invoice says of itself; the period ends at the closing.
pub const Heading = struct { from: date.Date, closing: date.Date, due: date.Date, account: ?[4]u8, declared: money.Money };

/// The first money after the cell that starts with `title`, in whichever column the summary of the invoice is.
pub fn summary(a: Allocator, lines: []const Line, title: []const u8) Allocator.Error!?money.Money {
    for (lines) |line| {
        for (line.cells, 1..) |cell, next| {
            if (std.mem.startsWith(u8, cell.text, title)) return moneyOf(a, line.cells[next..]);
        }
    }
    return null;
}

fn moneyOf(a: Allocator, found: []const cells.Cell) Allocator.Error!?money.Money {
    const amount = @import("infrastructure/importing/bank/amount.zig");
    for (found) |cell| {
        if (try amount.of(a, cell.text)) |value| return value;
    }
    return null;
}

pub fn document(issuer: documents.Issuer, heading: Heading, lines: []const documents.ParsedLine) documents.Document {
    return .{
        .issuer = issuer,
        .kind = .invoice,
        .account = heading.account,
        .from = heading.from,
        .to = heading.closing,
        .closing = heading.closing,
        .due = heading.due,
        .declared = heading.declared,
        .lines = lines,
    };
}
