//! The lines of a statement of Sicoob read one by one: a day opens an entry; a value alone goes to the last one still
//! without it, or else waits for the next; a sign alone goes to the last one still without it; any other line tells more
//! of the last.
const std = @import("std");
const Allocator = std.mem.Allocator;

const cells = @import("commons/pdf/cells.zig");
const Line = cells.Line;
const date = @import("domain/shared/date.zig");
const money = @import("domain/shared/money.zig");
const amounts = @import("infrastructure/importing/bank/amount.zig");
const texts = @import("infrastructure/importing/bank/texts.zig");

/// Where the history and the value start.
const history_column: texts.Span = .{ .from = 145, .to = 400 };
const value_column: texts.Span = .{ .from = 400 };

/// A movement or a balance as it is written: its day, history and value, and the lines under it (`details`).
pub const Entry = struct {
    day: date.Date,
    history: []const u8,
    details: std.ArrayList([]const u8) = .empty,
    /// Empty until it comes.
    value: []const u8 = "",
    sign: []const u8 = "",

    /// A `C` or a `*` with the value or no sign at all is positive, a `D` negative; null until the value came.
    pub fn amount(self: Entry, a: Allocator) Allocator.Error!?money.Money {
        if (self.value.len == 0) return null;
        return amounts.of(a, try std.mem.concat(a, u8, &.{ self.value, self.sign }));
    }

    fn signed(self: Entry) bool {
        if (self.sign.len > 0) return true;
        return self.value.len > 0 and !std.ascii.isDigit(self.value[self.value.len - 1]);
    }
};

/// The entries read so far, line by line; they live in the arena `a`.
const Reader = struct {
    a: Allocator,
    /// The last day of the statement, which gives the year of a day written without it.
    last_day: date.Date,
    entries: std.ArrayList(Entry) = .empty,
    /// A value that came before its entry; empty when there is none.
    waiting: []const u8 = "",

    fn current(self: *Reader) ?*Entry {
        return if (self.entries.items.len == 0) null else &self.entries.items[self.entries.items.len - 1];
    }

    fn read(self: *Reader, line: Line) Allocator.Error!void {
        const first = line.first().text;
        const alone = line.cells.len == 1;
        if (texts.dayOfYear(first, self.last_day)) |day| return self.dated(line, day);
        if (alone and isSign(first)) return self.sign(first);
        if (alone and try amounts.of(self.a, first) != null) return self.value(first);
        const entry = self.current() orelse return;
        try entry.details.append(self.a, try line.text(self.a));
    }

    fn dated(self: *Reader, line: Line, day: date.Date) Allocator.Error!void {
        var entry: Entry = .{ .day = day, .history = try texts.column(self.a, line, history_column) };
        entry.value = try texts.column(self.a, line, value_column);
        if (entry.value.len == 0) {
            entry.value = self.waiting;
            self.waiting = "";
        }
        try self.entries.append(self.a, entry);
    }

    fn sign(self: *Reader, text: []const u8) void {
        const entry = self.current() orelse return;
        if (!entry.signed()) entry.sign = text;
    }

    fn value(self: *Reader, text: []const u8) void {
        if (self.current()) |entry| {
            if (entry.value.len == 0) {
                entry.value = text;
                return;
            }
        }
        self.waiting = text;
    }
};

fn isSign(text: []const u8) bool {
    return text.len == 1 and std.mem.findScalar(u8, "CD*", text[0]) != null;
}

/// The entries between the title of the movement and the summary.
pub fn read(a: Allocator, lines: []const Line, last_day: date.Date) Allocator.Error![]const Entry {
    var reader: Reader = .{ .a = a, .last_day = last_day };
    var started = false;
    for (lines) |line| {
        if (!started) {
            started = std.mem.find(u8, try line.text(a), "HISTÓRICO DE MOVIMENTAÇÃO") != null;
            continue;
        }
        if (std.mem.eql(u8, line.first().text, "RESUMO")) break;
        if (!std.mem.eql(u8, line.first().text, "DATA")) try reader.read(line);
    }
    return reader.entries.items;
}
