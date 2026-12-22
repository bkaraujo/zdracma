//! What the Java dracma answered on an invented book (`fixtures/java/ledger.txt`, recorded by `ZigFixtureTest` of the Java
//! project): the same book is built from its `tx` lines and every other line is written again from the domain and compared.
const std = @import("std");
const Allocator = std.mem.Allocator;
const gpa = std.testing.allocator;

const book = @import("../book.zig");
const Book = book.Book;
const Id = book.Id;
const fixture = @import("../fixture.zig");
const periods = @import("domain/ledger/period.zig");
const statements = @import("domain/ledger/statement.zig");
const date = @import("domain/shared/date.zig");
const Money = @import("domain/shared/money.zig").Money;

const recorded = @embedFile("../../fixtures/java/ledger.txt");

const Key = struct { []const u8, Id };
const keys = [_]Key{
    .{ "bank_a", fixture.bank_a },   .{ "bank_b", fixture.bank_b },   .{ "card", fixture.card },
    .{ "market", fixture.market },   .{ "rent", fixture.rent },       .{ "games", fixture.games },
    .{ "salary", fixture.salary },   .{ "banks", fixture.banks },     .{ "cards", fixture.cards },
    .{ "housing", fixture.housing }, .{ "leisure", fixture.leisure }, .{ "work", fixture.work },
};

fn idOf(key: []const u8) Id {
    for (keys) |entry| {
        if (std.mem.eql(u8, entry[0], key)) return entry[1];
    }
    unreachable;
}

const Writer = struct {
    b: *Book,
    out: std.Io.Writer.Allocating,

    fn w(self: *Writer) *std.Io.Writer {
        return &self.out.writer;
    }

    fn name(self: *Writer, id: Id) !void {
        const account = self.b.ledger.chart.get(id);

        const kind = @import("domain/ledger/kind.zig");
        if (account.parent == null) return self.w().print("root:{s}", .{kind.code(account.type)});
        for (keys) |entry| {
            if (std.mem.eql(u8, &entry[1], &id)) return self.w().writeAll(entry[0]);
        }
        unreachable;
    }

    /// Sorted, joined by `|`.
    fn names(self: *Writer, found: []const Id) !void {
        var texts: std.ArrayList([]const u8) = .empty;
        for (found) |id| {
            var one: std.Io.Writer.Allocating = .init(self.b.scratch());
            var inner: Writer = .{ .b = self.b, .out = one };
            try inner.name(id);
            one = inner.out;
            try texts.append(self.b.scratch(), one.written());
        }
        std.mem.sort([]const u8, texts.items, {}, less);
        for (texts.items, 0..) |text, i| {
            if (i > 0) try self.w().writeAll("|");
            try self.w().writeAll(text);
        }
    }

    fn day(self: *Writer, value: date.Date) !void {
        try self.w().print("{d}-{d:0>2}-{d:0>2}", .{ value.year, value.month, value.day });
    }

    fn month(self: *Writer, value: date.YearMonth) !void {
        try self.w().print("{d}-{d:0>2}", .{ value.year, value.month });
    }

    fn csv(self: *Writer, values: []const Money) !void {
        for (values, 0..) |value, i| try self.w().print("{s}{d}", .{ if (i > 0) "," else "", value.cents });
    }
};

fn less(_: void, a: []const u8, b: []const u8) bool {
    return std.mem.lessThan(u8, a, b);
}

fn put(b: *Book, line: []const u8) !void {
    var fields = std.mem.splitScalar(u8, line, '\t');
    _ = fields.next();
    const description = fields.next().?;
    const day = try parseDay(fields.next().?);
    const realized = std.mem.eql(u8, fields.next().?, "1");
    const total = try std.fmt.parseInt(u16, fields.next().?, 10);
    const from = idOf(fields.next().?);
    const to = idOf(fields.next().?);
    const cents = try std.fmt.parseInt(i64, fields.next().?, 10);
    var spec = try b.draft(day, &.{ book.out(from, cents), book.in(to, cents) });
    spec.description = description;
    spec.realized = realized;
    if (total > 0) spec.plan = .{ .total = total };
    try book.expectDone(try b.create(spec));
}

fn parseDay(text: []const u8) !date.Date {
    return .{
        .year = try std.fmt.parseInt(u16, text[0..4], 10),
        .month = try std.fmt.parseInt(u8, text[5..7], 10),
        .day = try std.fmt.parseInt(u8, text[8..10], 10),
    };
}

fn statement(o: *Writer, key: []const u8, period: []const u8, found: statements.Statement) !void {
    const a = o.b.scratch();
    const ledger = &o.b.ledger;
    const w = o.w();
    try w.print("statement\t{s}\t{s}\t", .{ key, period });
    try o.day(found.first);
    try w.writeAll("\t");
    try o.day(found.last);
    try w.print("\t{d}\t{d}\t{d}\t{d}\t{d}\t{d}\n", .{
        found.opening.cents,           found.pending.cents,
        found.increases(ledger).cents, found.decreases(ledger).cents,
        found.closing(ledger).cents,   found.lines.len,
    });
    for (found.lines) |line| {
        try w.print("line\t{s}\t", .{line.tx.shown()});
        try o.day(line.tx.date);
        try w.print("\t{d}\t{d}\t{s}\t", .{
            found.value(ledger, line).cents,
            found.valueOf(ledger, line, true).cents,
            if (line.realized()) "1" else "0",
        });
        try o.names(try found.counterparts(ledger, a, line));
        try w.writeAll("\n");
    }
}

fn writeStatements(o: *Writer) !void {
    const a = o.b.scratch();
    const months = [_]date.YearMonth{
        .{ .year = 2026, .month = 3 },  .{ .year = 2026, .month = 10 }, .{ .year = 2026, .month = 11 },
        .{ .year = 2026, .month = 12 }, .{ .year = 2027, .month = 1 },  .{ .year = 2027, .month = 2 },
        .{ .year = 2027, .month = 5 },
    };
    for ([_][]const u8{ "bank_a", "bank_b", "card" }) |key| {
        for (months) |m| {
            var label: std.Io.Writer.Allocating = .init(a);
            var named: Writer = .{ .b = o.b, .out = label };
            try named.month(m);
            label = named.out;
            try statement(o, key, label.written(), (try statements.month(&o.b.ledger, a, idOf(key), m)).done);
        }
        for ([_]u16{ 2026, 2027 }) |year| {
            var label: [4]u8 = undefined;
            _ = std.fmt.bufPrint(&label, "{d}", .{year}) catch unreachable;
            try statement(o, key, &label, (try statements.year(&o.b.ledger, a, idOf(key), year)).done);
        }
    }
    for ([_][]const u8{ "market", "salary" }) |key| {
        const refused = (try statements.month(&o.b.ledger, a, idOf(key), months[1])) == .refused;
        try o.w().print("refused\t{s}\t{s}\n", .{ key, if (refused) "1" else "0" });
    }
}

fn writeInstallments(o: *Writer) !void {
    var month: date.YearMonth = .{ .year = 2026, .month = 9 };

    const installment_plan = @import("domain/ledger/installment_plan.zig");
    while (date.until(month, .{ .year = 2027, .month = 8 }) >= 0) : (month = date.plus(month, 1)) {
        const found = try installment_plan.of(&o.b.ledger, o.b.scratch(), month);
        try o.w().writeAll("installments\t");
        try o.month(month);
        try o.w().print("\t{d}\t{d}\t{d}\n", .{ found.plans.len, found.total.cents, found.remaining.cents });
        for (found.plans) |plan| {
            try o.w().print("plan\t{d}/{d}\t{d}\t{s}\n", .{
                plan.number,
                plan.transaction.installments,
                plan.value().cents,
                if (plan.realized()) "1" else "0",
            });
        }
    }
}

fn writeEvolution(o: *Writer) !void {
    const a = o.b.scratch();
    const first: date.YearMonth = .{ .year = 2026, .month = 10 };
    const today = try parseDay(recorded_today);

    const evolution = @import("domain/reporting/evolution.zig");
    const none = try evolution.evolution(&o.b.ledger, a, .{ .first = first, .span = 0, .today = today });
    try o.w().print("evolution-span\t{}\n", .{none == .refused});

    const sums = @import("domain/reporting/sums.zig");
    for ([_]bool{ false, true }) |planned| {
        const found = (try evolution.evolution(&o.b.ledger, a, .{ .first = first, .span = 4, .planned = planned, .today = today })).done;
        try o.w().print("evolution\t{}\t{d}\t", .{ planned, found.elapsed });
        try o.csv(found.revenue);
        try o.w().writeAll("\n");
        for (found.rows) |row| {
            try o.w().writeAll("erow\t");
            try o.name(row.account);
            try o.w().writeAll("\t");
            try o.csv(row.values);
            try o.w().print("\t{d}\t{d}\n", .{ row.total.cents, row.average.cents });
        }
        const range: periods.Range = .{ .first = date.first(first), .last = date.last(.{ .year = 2027, .month = 1 }) };
        for ([_][]const u8{ "market", "rent", "games", "salary" }) |key| {
            try o.w().print("entries\t{}\t{s}\t4\n", .{ planned, key });
            for (try sums.entries(&o.b.ledger, a, .{ .account = idOf(key), .range = range, .planned = planned })) |entry| {
                try o.w().print("entry\t{s}\t", .{entry.transaction.shown()});
                try o.day(entry.transaction.date);
                try o.w().print("\t{d}\t{s}\n", .{ entry.value.cents, if (entry.transaction.realized) "1" else "0" });
            }
        }
        try o.w().print("years\t{}\t", .{planned});
        try joined(o.w(), try evolution.years(&o.b.ledger, a, planned));
        try o.w().writeAll("\n");
    }
}

fn joined(w: *std.Io.Writer, years: []const u16) !void {
    for (years, 0..) |year, i| try w.print("{s}{d}", .{ if (i > 0) "," else "", year });
}

fn writeNetWorth(o: *Writer) !void {
    const a = o.b.scratch();
    const first: date.YearMonth = .{ .year = 2026, .month = 10 };

    const net_worth = @import("domain/reporting/net_worth.zig");
    try o.w().print("networth-span\t{}\n", .{(try net_worth.netWorth(&o.b.ledger, a, first, 0)) == .refused});
    for ([_]u16{ 4, 1 }) |span| {
        const found = (try net_worth.netWorth(&o.b.ledger, a, first, span)).done;
        try o.w().print("networth\t{d}\t{d}\t", .{ span, found.previous.cents });
        try o.csv(found.worth);
        try o.w().writeAll("\t");
        try joined(o.w(), try net_worth.years(&o.b.ledger, a));
        try o.w().writeAll("\n");
        for (found.rows) |row| {
            try o.w().writeAll("nrow\t");
            try o.name(row.account);
            try o.w().print("\t{s}\t{d}\n", .{ if (row.liability) "1" else "0", row.variation.cents });
            for (row.months) |m| {
                try o.w().print("nmonth\t{d}\t{d}\t{d}\t{d}\n", .{ m.previous.cents, m.raised.cents, m.amortized.cents, m.balance.cents });
            }
        }
    }
    const listed = [_]struct { []const u8, []const u8, date.YearMonth }{
        .{ "bank_a", "bank_a", .{ .year = 2026, .month = 11 } }, .{ "bank_a", "bank_a", .{ .year = 2027, .month = 1 } },
        .{ "bank_b", "bank_b", .{ .year = 2026, .month = 11 } }, .{ "bank_b", "bank_b", .{ .year = 2027, .month = 1 } },
        .{ "card", "card", .{ .year = 2026, .month = 11 } },     .{ "card", "card", .{ .year = 2027, .month = 1 } },
        .{ "market", "market", .{ .year = 2026, .month = 11 } }, .{ "market", "market", .{ .year = 2027, .month = 1 } },
        .{ "cards", "cards", .{ .year = 2027, .month = 1 } },
    };
    for (listed) |entry| {
        const range: periods.Range = .{ .first = date.first(first), .last = date.last(entry[2]) };
        const found = try net_worth.lines(&o.b.ledger, a, .{ .account = idOf(entry[1]), .range = range });
        try o.w().print("nlines\t{s}\t", .{entry[0]});
        try o.month(entry[2]);
        try o.w().print("\t{d}\n", .{found.len});
        for (found) |line| {
            try o.w().print("nline\t{s}\t", .{line.transaction.shown()});
            try o.day(line.transaction.date);
            try o.w().print("\t{d}\t", .{line.value.cents});
            try o.names(line.counterparts);
            try o.w().writeAll("\n");
        }
    }
}

const recorded_today = blk: {
    const end = std.mem.indexOfScalar(u8, recorded, '\n').?;
    break :blk recorded["today\t".len..end];
};

fn expectSame(expected: []const u8, actual: []const u8) !void {
    var want = std.mem.splitScalar(u8, expected, '\n');
    var have = std.mem.splitScalar(u8, actual, '\n');
    var number: usize = 0;
    while (true) : (number += 1) {
        const a = want.next();
        const b = have.next();
        if (a == null and b == null) return;
        if (a == null or b == null or !std.mem.eql(u8, a.?, b.?)) {
            std.debug.print("line {d} of the Java: {?s}\n        of the Zig:  {?s}\n", .{ number, a, b });
            return error.TestExpectedEqual;
        }
    }
}

test "answers on the book of the Java as the Java does" {
    var b: Book = try .init(gpa);
    defer b.deinit();
    var kept: std.Io.Writer.Allocating = .init(b.scratch());
    var lines = std.mem.splitScalar(u8, recorded, '\n');
    while (lines.next()) |line| {
        if (std.mem.startsWith(u8, line, "tx\t")) {
            try put(&b, line);
        } else if (!std.mem.startsWith(u8, line, "today\t")) {
            try kept.writer.print("{s}\n", .{line});
        }
    }
    var o: Writer = .{ .b = &b, .out = .init(b.scratch()) };
    try writeStatements(&o);
    try writeInstallments(&o);
    try writeEvolution(&o);
    try writeNetWorth(&o);
    // The recorded text ends with a line break the empty last field stands for.
    try expectSame(std.mem.trimEnd(u8, kept.written(), "\n"), std.mem.trimEnd(u8, o.out.written(), "\n"));
}

const statements_read = [_][]const u8{
    "btg-statement-2026-07",          "btg-statement-2026-08",          "btg-statement-2026-09",          "btg-statement-2026-10",
    "sicoob-statement-2026-07",       "sicoob-statement-2026-08",       "sicoob-statement-2026-09",       "sicoob-statement-2026-10",
    "flash-statement-2026-07",        "flash-statement-2026-08",        "flash-statement-2026-09",        "flash-statement-2026-10",
    "santander-consolidated-2026-07", "santander-consolidated-2026-08", "santander-consolidated-2026-09", "santander-consolidated-2026-10",
    "santander-statement-2026-11",    "santander-statement-2026-12",    "santander-statement-2027-01",    "santander-statement-2027-02",
};

// `fixtures/java/readers/<name>.txt` is what `FileDocumentReader` of the Java read from the same invented file (`ZigReadersTest`);
// `<name>.expected` is what the Zig readers read (`importing_fixture_test.zig` checks it against the file).
test "reads the invented statements into the lines the Java reads" {
    inline for (statements_read) |name| {
        try std.testing.expectEqualStrings(@embedFile("../../fixtures/" ++ name ++ ".expected"), @embedFile("../../fixtures/java/readers/" ++ name ++ ".txt"));
    }
}
