//! The functions of `importing/layout/sicoob_entries`; the types name the ones that are their methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const pdf = @import("commons/pdf.zig");
const date = @import("commons/time.zig").date;
const money = @import("domain/shared.zig").money;
const types = @import("infrastructure/importing/layout/sicoob_entries/types.zig");
const Entry = types.Entry;
const Reader = types.Reader;

/// A `C` or a `*` with the value or no sign at all is positive, a `D` negative; null until the value came.
pub fn amount(self: Entry, a: Allocator) Allocator.Error!?money.Money {
    if (self.value.len == 0) return null;

    const amounts = @import("infrastructure/importing/bank/amount.zig");
    return amounts.of(a, try std.mem.concat(a, u8, &.{ self.value, self.sign }));
}

pub fn signed(self: Entry) bool {
    if (self.sign.len > 0) return true;
    return self.value.len > 0 and !std.ascii.isDigit(self.value[self.value.len - 1]);
}

pub fn isSign(text: []const u8) bool {
    return text.len == 1 and std.mem.findScalar(u8, "CD*", text[0]) != null;
}

/// The entries between the title of the movement and the summary.
pub fn read(a: Allocator, lines: []const pdf.Line, last_day: date.Date) Allocator.Error![]const Entry {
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
