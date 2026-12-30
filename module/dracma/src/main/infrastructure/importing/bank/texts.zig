//! What the layouts look for in the lines of a document, and the amounts and days as the banks write them.
const std = @import("std");
const Allocator = std.mem.Allocator;

const cells = @import("commons/pdf/cells.zig");
const Line = cells.Line;
const date = @import("domain/shared/date.zig");

/// Any run of spaces (a no-break one, a thin one) made one plain space, without those of the ends.
pub fn plain(a: Allocator, source: []const u8) Allocator.Error![]const u8 {
    var result: std.ArrayList(u8) = .empty;
    var pending = false;
    var view = std.unicode.Utf8View.initUnchecked(source).iterator();
    while (view.nextCodepointSlice()) |slice| {
        if (isSpace(slice)) {
            pending = result.items.len > 0;
            continue;
        }
        if (pending) try result.append(a, ' ');
        pending = false;
        try result.appendSlice(a, slice);
    }
    return result.items;
}

/// The spaces that are not ASCII, each as its bytes in UTF-8.
const spaces = [_][]const u8{
    "\u{a0}",   "\u{2000}", "\u{2001}", "\u{2002}", "\u{2003}", "\u{2004}", "\u{2005}",
    "\u{2006}", "\u{2007}", "\u{2008}", "\u{2009}", "\u{200a}", "\u{202f}", "\u{3000}",
};

/// The ASCII spaces, the no-break one and the typographic ones.
fn isSpace(slice: []const u8) bool {
    if (slice.len == 1) return std.ascii.isWhitespace(slice[0]);
    for (spaces) |space| {
        if (std.mem.eql(u8, space, slice)) return true;
    }
    return false;
}

/// The parts that are not blank, apart by one space.
pub fn join(a: Allocator, parts: []const []const u8) Allocator.Error![]const u8 {
    var result: std.ArrayList(u8) = .empty;
    for (parts) |part| {
        const text = try plain(a, part);
        if (text.len == 0) continue;
        if (result.items.len > 0) try result.append(a, ' ');
        try result.appendSlice(a, text);
    }
    return result.items;
}

/// A column of the page: from `from` on, before `to`, in the unit of `Cell.left`. Without `to`, to the end of the line.
pub const Span = struct { from: i32, to: i32 = std.math.maxInt(i32) };

/// The cells of `line` that start in the span, apart by a space.
pub fn column(a: Allocator, line: ?Line, span: Span) Allocator.Error![]const u8 {
    var parts: std.ArrayList([]const u8) = .empty;
    const found = line orelse return "";
    for (found.cells) |cell| {
        if (cell.left >= span.from and cell.left < span.to) try parts.append(a, cell.text);
    }
    return join(a, parts.items);
}

/// Whether a line has `text` in it.
pub fn has(a: Allocator, lines: []const Line, text: []const u8) Allocator.Error!bool {
    return try after(a, lines, text) != null;
}

/// What comes after `marker` in the first line that has it, with plain spaces.
pub fn after(a: Allocator, lines: []const Line, marker: []const u8) Allocator.Error!?[]const u8 {
    for (lines) |line| {
        const text = try plain(a, try line.text(a));
        const at = std.mem.find(u8, text, marker) orelse continue;
        return text[at + marker.len ..];
    }
    return null;
}

/// The last four digits of the number at the start of `text`, made of digits and of `punctuation`.
pub fn accountEnd(a: Allocator, text: []const u8, punctuation: []const u8) Allocator.Error!?[4]u8 {
    var digits: std.ArrayList(u8) = .empty;
    for (text) |c| {
        if (std.ascii.isDigit(c)) {
            try digits.append(a, c);
        } else if (std.mem.findScalar(u8, punctuation, c) == null) break;
    }
    return if (digits.items.len < 4) null else digits.items[digits.items.len - 4 ..][0..4].*;
}

/// Whether `text` has the shape, `0` standing for a digit.
pub fn shaped(text: []const u8, shape: []const u8) bool {
    if (text.len != shape.len) return false;
    for (text, shape) |c, wanted| {
        const fits = if (wanted == '0') std.ascii.isDigit(c) else c == wanted;
        if (!fits) return false;
    }
    return true;
}

/// No bank wrote a day before it: a year such as 0001 is no year of a document.
const first_year = 1900;

/// `31/12/2026` at the start of `text`.
pub fn day(text: []const u8) ?date.Date {
    if (text.len < 10 or !shaped(text[0..10], "00/00/0000")) return null;
    const year = number(u16, text[6..10]);
    if (year < first_year) return null;
    return checked(.{ .year = year, .month = number(u8, text[3..5]), .day = number(u8, text[0..2]) });
}

/// `31/12`, of the year of `last`, the last day of the document; after it, of the year before. `29/02` is of the last
/// year that has it.
pub fn dayOfYear(text: []const u8, last: date.Date) ?date.Date {
    if (!shaped(text, "00/00")) return null;
    // Eight years at most from one 29th of February to the next.
    for (0..9) |back| {
        const year = last.year -| @as(u16, @intCast(back));
        const found = checked(.{ .year = year, .month = number(u8, text[3..5]), .day = number(u8, text[0..2]) }) orelse continue;
        if (date.order(found, last) != .gt) return found;
    }
    return null;
}

fn checked(found: date.Date) ?date.Date {
    return if (date.valid(found)) found else null;
}

/// Of digits only, few enough to fit.
pub fn number(comptime T: type, digits: []const u8) T {
    var result: T = 0;
    for (digits) |c| result = result * 10 + (c - '0');
    return result;
}
