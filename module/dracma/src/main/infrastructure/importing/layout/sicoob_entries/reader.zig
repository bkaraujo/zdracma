//! The methods of `Reader`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const pdf = @import("commons/pdf.zig");
const date = @import("commons/time.zig").date;
const texts = @import("infrastructure/importing/bank/texts.zig");
const types = @import("infrastructure/importing/layout/sicoob_entries/types.zig");
const Entry = types.Entry;
const Reader = types.Reader;

/// Where the history and the value start.
const history_column: texts.Span = .{ .from = 145, .to = 400 };
const value_column: texts.Span = .{ .from = 400 };

fn current(self: *Reader) ?*Entry {
    return if (self.entries.items.len == 0) null else &self.entries.items[self.entries.items.len - 1];
}

pub fn read(self: *Reader, line: pdf.Line) Allocator.Error!void {
    const first = line.first().text;
    const alone = line.cells.len == 1;
    if (texts.dayOfYear(first, self.last_day)) |day| return dated(self, line, day);

    const sicoob_entries = @import("infrastructure/importing/layout/sicoob_entries/sicoob_entries.zig");
    if (alone and sicoob_entries.isSign(first)) return sign(self, first);

    const amounts = @import("infrastructure/importing/bank/amount.zig");
    if (alone and try amounts.of(self.a, first) != null) return value(self, first);
    const entry = current(self) orelse return;
    try entry.details.append(self.a, try line.text(self.a));
}

fn dated(self: *Reader, line: pdf.Line, day: date.Date) Allocator.Error!void {
    var entry: Entry = .{ .day = day, .history = try texts.column(self.a, line, history_column) };
    entry.value = try texts.column(self.a, line, value_column);
    if (entry.value.len == 0) {
        entry.value = self.waiting;
        self.waiting = "";
    }
    try self.entries.append(self.a, entry);
}

fn sign(self: *Reader, text: []const u8) void {
    const entry = current(self) orelse return;
    if (!entry.signed()) entry.sign = text;
}

fn value(self: *Reader, text: []const u8) void {
    if (current(self)) |entry| {
        if (entry.value.len == 0) {
            entry.value = text;
            return;
        }
    }
    self.waiting = text;
}
