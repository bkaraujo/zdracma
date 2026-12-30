//! The invoice of the card of Santander: the detail in two columns, each entry its day (`dd/mm`), description,
//! installment and value in reais. A purchase leaves the card; a credit comes back; the payment of the last invoice is of
//! the checking account and not of this one.
const std = @import("std");
const Allocator = std.mem.Allocator;

const pdf = @import("commons/pdf.zig");
const documents = @import("domain/importing/document.zig");
const date = @import("domain/shared/date.zig");
const money = @import("domain/shared/money.zig");
const Money = money.Money;
const amount = @import("infrastructure/importing/bank/amount.zig");
const invoices = @import("infrastructure/importing/bank/invoice.zig");
const texts = @import("infrastructure/importing/bank/texts.zig");

/// Where the right column starts.
const right_column = 300;
/// Where the description, the installment and the value in reais are.
const day_column: texts.Span = .{ .from = 25, .to = 50 };
const description: texts.Span = .{ .from = 50, .to = 160 };
const installment_column: texts.Span = .{ .from = 160, .to = 180 };
const value_column: texts.Span = .{ .from = 180, .to = 238 };

pub fn accepts(a: Allocator, lines: []const pdf.Line) Allocator.Error!bool {
    return try texts.has(a, lines, "Detalhamento da Fatura") and try texts.has(a, lines, "SANTANDER");
}

/// The entries of the detail read so far, a purchase as a negative amount; the list lives in the arena `a`.
const Entries = struct {
    a: Allocator,
    closing: date.Date,
    list: std.ArrayList(documents.ParsedLine) = .empty,

    fn read(self: *Entries, line: pdf.Line) Allocator.Error!void {
        const written = try texts.column(self.a, line, day_column);
        const purchase = texts.dayOfYear(written, self.closing) orelse return self.tax(line);
        const value = try amount.of(self.a, try texts.column(self.a, line, value_column)) orelse return;
        const name = try texts.column(self.a, line, description);
        if (value.isNegative() and std.mem.startsWith(u8, name, "PAGAMENTO")) return;
        const parcel = try texts.column(self.a, line, installment_column);
        const full = if (parcel.len == 0) name else try std.fmt.allocPrint(self.a, "{s} ({s})", .{ name, parcel });
        const day = invoices.fallsOn(purchase, invoices.installment(parcel), self.closing);
        try self.list.append(self.a, .{ .date = day, .name = full, .amount = value.negated() });
    }

    /// The IOF of the purchases abroad is a line without a day: it goes on that of the entry before it.
    fn tax(self: *Entries, line: pdf.Line) Allocator.Error!void {
        const name = try texts.column(self.a, line, description);
        if (!std.mem.startsWith(u8, name, "IOF") or self.list.items.len == 0) return;
        const value = try amount.of(self.a, try texts.column(self.a, line, value_column)) orelse return;
        try self.list.append(self.a, .{ .date = self.list.items[self.list.items.len - 1].date, .name = name, .amount = value.negated() });
    }
};

/// Where the day of an entry starts: a `dd/mm` with its description right after it.
fn dayAt(cell: pdf.Cell, next: pdf.Cell) ?i32 {
    const gap = next.left - cell.left;
    return if (gap > 15 and gap < 25 and texts.shaped(cell.text, "00/00")) cell.left else null;
}

/// The columns are not as far apart in every invoice: it is the distance between the days of the first entry of each.
fn columnsOf(lines: []const pdf.Line) invoices.Columns {
    var left: ?i32 = null;
    var right: ?i32 = null;
    for (lines) |line| {
        for (line.cells[0 .. line.cells.len - 1], line.cells[1..]) |cell, next| {
            const day = dayAt(cell, next) orelse continue;
            if (day < right_column) left = left orelse day else right = right orelse day;
        }
    }
    const none: invoices.Columns = .{ .right = right_column, .offset = 0 };
    const from = left orelse return none;
    const to = right orelse return none;
    return .{ .right = right_column, .offset = to - from };
}

/// What the detail must add up to: the expenses here and abroad less the credits, leaving the card.
fn declaredOf(a: Allocator, lines: []const pdf.Line) Allocator.Error!?Money {
    const home = try invoices.summary(a, lines, "(+) Total Despesas/Débitos no Brasil") orelse return null;
    const abroad = try invoices.summary(a, lines, "(+) Total Despesas/Débitos no Exterior") orelse return null;
    const credits = try invoices.summary(a, lines, "(-) Total de créditos") orelse return null;
    return credits.minus(home).minus(abroad);
}

fn headingOf(a: Allocator, lines: []const pdf.Line) Allocator.Error!?invoices.Heading {
    const due = try dueOf(a, lines) orelse return null;
    const closing = closingOf(lines, due) orelse return null;
    const declared = try declaredOf(a, lines) orelse return null;
    const from = date.fromSerial(date.serial(date.addMonths(closing, -1)) + 1);
    return .{ .from = from, .closing = closing, .due = due, .account = try cardOf(a, lines), .declared = declared };
}

/// "até 09/12.", which ends the sentence of the top of the first page in a line of its own.
fn closingOf(lines: []const pdf.Line, due: date.Date) ?date.Date {
    const before = "até ";
    for (lines) |line| {
        const text = line.first().text;
        if (text.len < before.len + 6 or text[text.len - 1] != '.') continue;
        const end = text[text.len - before.len - 6 .. text.len - 1];
        if (!std.mem.startsWith(u8, end, before)) continue;
        return texts.dayOfYear(end[before.len..], due) orelse continue;
    }
    return null;
}

/// The first full day on a line of its own after the title "Vencimento".
fn dueOf(a: Allocator, lines: []const pdf.Line) Allocator.Error!?date.Date {
    var titled = false;
    for (lines) |line| {
        if (std.mem.find(u8, try line.text(a), "Vencimento") != null) titled = true;
        if (!titled) continue;
        for (line.cells) |cell| {
            if (cell.text.len == 10) return texts.day(cell.text) orelse continue;
        }
    }
    return null;
}

/// The end of the number of the card, written as `1234 XXXX XXXX 5678`.
fn cardOf(a: Allocator, lines: []const pdf.Line) Allocator.Error!?[4]u8 {
    const found = try texts.after(a, lines, " XXXX XXXX ") orelse return null;
    return texts.accountEnd(a, found, "");
}

pub fn parse(a: Allocator, lines: []const pdf.Line) Allocator.Error!?documents.Document {
    const heading = try headingOf(a, lines) orelse return null;
    var entries: Entries = .{ .a = a, .closing = heading.closing };
    for (try invoices.halves(a, lines, columnsOf(lines))) |half| {
        for (half) |line| try entries.read(line);
    }
    return invoices.document(.santander, heading, entries.list.items);
}
