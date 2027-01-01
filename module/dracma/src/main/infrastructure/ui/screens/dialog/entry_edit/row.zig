//! The methods of `Row`.
const std = @import("std");

const date = @import("commons/time.zig").date;
const lines = @import("domain/ledger.zig").transaction.lines;
const types = @import("infrastructure/ui/screens/dialog/entry_edit/types.zig");
const Row = types.Row;

pub fn init(gpa: std.mem.Allocator, line: lines.Line, day: date.Date, locked: bool) !Row {
    var row: Row = .{
        .line = line,
        .from = line.from,
        .to = line.to,
        .day = day,
        .year = day.year,
        .cents = line.amount.cents,
        .installment = .init(gpa),
        .memo = .init(gpa),
        .lists = .{ .init(gpa), .init(gpa), .init(gpa) },
        .locked = locked,
    };
    errdefer row.deinit();
    if (line.memo != null) row.line.memo = "";
    var buffer: [8]u8 = undefined;
    const number = if (line.installment) |value| try std.fmt.bufPrint(&buffer, "{d}", .{value}) else "";
    try row.installment.set(number);
    try row.memo.set(line.memo orelse "");
    return row;
}

/// The line as it was, for the one of a closed month; its memo is good while the row is.
pub fn kept(self: *const Row) lines.Line {
    var line = self.line;
    if (line.memo != null) line.memo = self.memo.slice();
    return line;
}

pub fn deinit(self: *Row) void {
    self.installment.deinit();
    self.memo.deinit();
    for (&self.lists) |*each| each.deinit();
}
