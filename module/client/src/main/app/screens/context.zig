//! What every screen gets on each frame: the book, the period of the top bar, today, the top bar's action and the
//! search; and small helpers to show money and names.
const std = @import("std");
const date = @import("domain/date.zig");
const ids = @import("domain/id.zig");
const charts = @import("domain/accounting/chart.zig");
const money = @import("domain/money.zig");
const books = @import("app/book.zig");
const moneys = @import("ui/widgets/money.zig");
const Allocator = std.mem.Allocator;

pub const Context = struct {
    book: *books.Book,
    scratch: Allocator,
    period: date.YearMonth,
    today: date.Date,
    /// The top bar's action was pressed on this frame.
    acted: bool = false,
    search: []const u8 = "",

    pub fn chart(self: *const Context) *const charts.Chart {
        return &self.book.ledger().chart;
    }

    /// The account's name, or a dash for an account no longer there.
    pub fn name(self: *const Context, id: ids.Id) []const u8 {
        const account = self.chart().find(id) orelse return "—";
        return account.name;
    }

    /// Money with 2 places, in the scratch.
    pub fn amount(self: *const Context, value: money.Money) ![]const u8 {
        return cents(self.scratch, value.cents);
    }

    /// Whether `text` holds the search, ignoring case (ASCII).
    pub fn matches(self: *const Context, text: []const u8) bool {
        return self.search.len == 0 or std.ascii.findIgnoreCase(text, self.search) != null;
    }
};

pub fn cents(scratch: Allocator, value: i64) ![]const u8 {
    var buffer: moneys.Buffer = undefined;
    return scratch.dupe(u8, moneys.format(&buffer, value));
}

/// "15/12/2026".
pub fn day(scratch: Allocator, value: date.Date) ![]const u8 {
    return std.fmt.allocPrint(scratch, "{d:0>2}/{d:0>2}/{d}", .{ value.day, value.month, value.year });
}

/// "49,50%" of `part` in `whole`; 0,00% when `whole` is zero.
pub fn percent(scratch: Allocator, part: i64, whole: i64) ![]const u8 {
    const hundredths: i64 = if (whole == 0) 0 else @divTrunc(part * 10_000, whole);
    const sign: []const u8 = if (hundredths < 0) "-" else "";
    const size = @abs(hundredths);
    return std.fmt.allocPrint(scratch, "{s}{d},{d:0>2}%", .{ sign, size / 100, size % 100 });
}
