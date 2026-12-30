//! The invoice of the card of BTG Pactual: the entries in two columns, each its day (`10 Dez`), description and value.
//! A purchase abroad is written in dollars and followed by its conversion to reais; the payment of the last invoice is of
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

/// Where the two columns of the detail are; the next two are of the left one, as `halves` moves the right one onto it.
const columns: invoices.Columns = .{ .right = 300, .offset = 272 };
/// Where the description of an entry is.
const description: texts.Span = .{ .from = 60, .to = 160 };
/// Where the value of an entry is, in reais or in dollars.
const value_column: texts.Span = .{ .from = 160, .to = 300 };

/// The months as the day of an entry writes them, January first.
const months = [_][]const u8{ "Jan", "Fev", "Mar", "Abr", "Mai", "Jun", "Jul", "Ago", "Set", "Out", "Nov", "Dez" };
/// The months as the title of the invoice writes them, January first.
const full_months = [_][]const u8{
    "Janeiro", "Fevereiro", "Março",    "Abril",   "Maio",     "Junho",
    "Julho",   "Agosto",    "Setembro", "Outubro", "Novembro", "Dezembro",
};

pub fn accepts(a: Allocator, lines: []const pdf.Line) Allocator.Error!bool {
    return try texts.has(a, lines, "Período de compras:") and try texts.has(a, lines, "BTG Pactual");
}

/// A purchase in dollars, without its value: the one in reais comes in the line of the conversion.
const Foreign = struct { date: date.Date, name: []const u8 };

/// The entries of the detail read so far, a purchase as a negative amount; the list lives in the arena `a`.
const Entries = struct {
    a: Allocator,
    closing: date.Date,
    list: std.ArrayList(documents.ParsedLine) = .empty,
    /// A purchase in dollars waiting for its value in reais.
    waiting: ?Foreign = null,

    fn read(self: *Entries, line: pdf.Line) Allocator.Error!void {
        if (std.mem.startsWith(u8, line.first().text, "Conversão para")) return self.convert(line);
        const purchase = dayOf(line.first().text, self.closing) orelse return;
        const name = try texts.column(self.a, line, description);
        const written = try texts.column(self.a, line, value_column);
        const day = invoices.fallsOn(purchase, installmentOf(name), self.closing);
        if (std.mem.startsWith(u8, written, "US$")) {
            self.waiting = .{ .date = day, .name = name };
            return;
        }
        const value = try amount.of(self.a, written) orelse return;
        if (std.mem.startsWith(u8, name, "Pagamento de fatura")) return;
        try self.list.append(self.a, .{ .date = day, .name = name, .amount = value.negated() });
    }

    fn convert(self: *Entries, line: pdf.Line) Allocator.Error!void {
        const foreign = self.waiting orelse return;
        const value = try amount.of(self.a, line.last().text) orelse return;
        self.waiting = null;
        try self.list.append(self.a, .{ .date = foreign.date, .name = foreign.name, .amount = value.negated() });
    }
};

/// `10 Dez`, of the year of the closing, or of the one before.
fn dayOf(text: []const u8, closing: date.Date) ?date.Date {
    if (text.len != 6 or !texts.shaped(text[0..3], "00 ")) return null;
    for (months, 1..) |name, month| {
        if (!std.mem.eql(u8, text[3..], name)) continue;
        const written = [5]u8{ text[0], text[1], '/', '0' + @as(u8, @intCast(month / 10)), '0' + @as(u8, @intCast(month % 10)) };
        return texts.dayOfYear(&written, closing);
    }
    return null;
}

/// The `2` of a name that ends in `(2/10)`.
fn installmentOf(name: []const u8) u8 {
    const open = std.mem.findScalarLast(u8, name, '(') orelse return 1;
    const slash = std.mem.findScalarPos(u8, name, open, '/') orelse return 1;
    return std.fmt.parseInt(u8, name[open + 1 .. slash], 10) catch 1;
}

/// The month and year of "fatura de Janeiro de 2027".
fn monthOf(a: Allocator, lines: []const pdf.Line) Allocator.Error!?date.YearMonth {
    for (full_months, 1..) |name, month| {
        const title = try std.mem.concat(a, u8, &.{ "fatura de ", name, " de " });
        const rest = try texts.after(a, lines, title) orelse continue;
        if (rest.len < 4 or !texts.shaped(rest[0..4], "0000")) continue;
        return .{ .year = texts.number(u16, rest[0..4]), .month = @intCast(month) };
    }
    return null;
}

/// The first day of the month of the invoice at or after the day written after "Vencimento:".
fn dueOf(a: Allocator, lines: []const pdf.Line) Allocator.Error!?date.Date {
    const month = try monthOf(a, lines) orelse return null;
    const written = try texts.after(a, lines, "Vencimento: ") orelse return null;
    if (written.len < 5) return null;
    return texts.dayOfYear(written[0..5], date.last(month));
}

/// The days of the purchases of the invoice, both included.
const Period = struct { from: date.Date, closing: date.Date };

/// "Período de compras: 10/11 até 09/12", of the year of the day of payment.
fn periodOf(a: Allocator, lines: []const pdf.Line, due: date.Date) Allocator.Error!?Period {
    const written = try texts.after(a, lines, "Período de compras: ") orelse return null;
    const between = " até ";
    if (written.len < 10 + between.len or !std.mem.eql(u8, written[5..][0..between.len], between)) return null;
    const closing = texts.dayOfYear(written[5 + between.len ..][0..5], due) orelse return null;
    const from = texts.dayOfYear(written[0..5], closing) orelse return null;
    return .{ .from = from, .closing = closing };
}

/// What the detail must add up to, leaving the card, as the first page sums it up: what is to be paid less what was
/// left of before. It does not come from the detail, so a part of it that is not read shows.
fn declaredOf(a: Allocator, lines: []const pdf.Line) Allocator.Error!?Money {
    const before = try invoices.summary(a, lines, "Saldo fatura anterior") orelse return null;
    const to_pay = try invoices.summary(a, lines, "Total a pagar") orelse return null;
    return before.minus(to_pay);
}

fn headingOf(a: Allocator, lines: []const pdf.Line) Allocator.Error!?invoices.Heading {
    const due = try dueOf(a, lines) orelse return null;
    const period = try periodOf(a, lines, due) orelse return null;
    const declared = try declaredOf(a, lines) orelse return null;
    const card = if (try texts.after(a, lines, "cartão final ")) |number| try texts.accountEnd(a, number, "") else null;
    return .{ .from = period.from, .closing = period.closing, .due = due, .account = card, .declared = declared };
}

pub fn parse(a: Allocator, lines: []const pdf.Line) Allocator.Error!?documents.Document {
    const heading = try headingOf(a, lines) orelse return null;
    var entries: Entries = .{ .a = a, .closing = heading.closing };
    for (try invoices.halves(a, lines, columns)) |half| {
        entries.waiting = null;
        for (half) |line| try entries.read(line);
    }
    return invoices.document(.btg, heading, entries.list.items);
}
