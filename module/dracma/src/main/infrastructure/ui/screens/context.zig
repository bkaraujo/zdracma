//! What every screen gets on each frame: the book, the period of the top bar, today, the top bar's action and the
//! search; and small helpers to show money and names.
const std = @import("std");
const Allocator = std.mem.Allocator;

const mirrors = @import("infrastructure/ui/screens/facade/mirror.zig");
const books = @import("infrastructure/ui/shell/book.zig");
const i18n = @import("commons/i18n.zig");
const charts = @import("domain/ledger/chart.zig");
const date = @import("domain/shared/date.zig");
const ids = @import("domain/shared/id.zig");
const money = @import("domain/shared/money.zig");
const refusals = @import("domain/shared/refusal.zig");

pub const Context = struct {
    book: *books.Book,
    scratch: Allocator,
    period: date.YearMonth,
    today: date.Date,
    /// The top bar's action was pressed on this frame.
    acted: bool = false,
    search: []const u8 = "",
    /// The messages of the refusals; without them a refusal shows its key.
    catalog: ?i18n.Catalog = null,
    /// The chart as the facade keeps it, where the app has one: the Plano de contas shows and writes it.
    source: ?*mirrors.Mirror = null,
    /// The copy of `source` that `chart` answers: only the Plano de contas, whose ids are the ones of the facade.
    shown: ?*const charts.Chart = null,

    pub fn chart(self: *const Context) *const charts.Chart {
        return self.shown orelse &self.book.ledger().chart;
    }

    /// Where the writes of the chart go, when they go through the facade.
    pub fn facade(self: *const Context) ?*mirrors.Mirror {
        return if (self.shown != null) self.source else null;
    }

    /// The account's name, or a dash for an account no longer there.
    pub fn name(self: *const Context, id: ids.Id) []const u8 {
        const account = self.chart().find(id) orelse return "—";

        const names = @import("infrastructure/ui/screens/names.zig");
        return if (account.parent == null) names.roots.get(account.type) else account.name;
    }

    /// Steps from the account to its root.
    pub fn depth(self: *const Context, id: ids.Id) u8 {
        const found = self.chart();
        var account = found.get(id);
        var steps: u8 = 0;
        while (found.parentOf(account)) |parent| : (steps += 1) account = parent;
        return steps;
    }

    /// Money with 2 places, in the scratch.
    pub fn amount(self: *const Context, value: money.Money) ![]const u8 {
        return cents(self.scratch, value.cents);
    }

    /// The refusal in words, in the scratch.
    pub fn refusal(self: *const Context, refused: refusals.Refusal) ![]const u8 {
        const catalog = self.catalog orelse return refused.key;
        var out: std.Io.Writer.Allocating = .init(self.scratch);
        try refused.render(&out.writer, catalog, .pt_BR);
        return out.written();
    }

    /// Whether `text` holds the search, ignoring case (ASCII).
    pub fn matches(self: *const Context, text: []const u8) bool {
        return self.search.len == 0 or std.ascii.findIgnoreCase(text, self.search) != null;
    }
};

pub fn cents(scratch: Allocator, value: i64) ![]const u8 {
    const moneys = @import("infrastructure/ui/widgets/money.zig");
    var buffer: moneys.Buffer = undefined;
    return scratch.dupe(u8, moneys.format(&buffer, value));
}

/// "15/12/2026".
pub fn day(scratch: Allocator, value: date.Date) ![]const u8 {
    return std.fmt.allocPrint(scratch, "{d:0>2}/{d:0>2}/{d}", .{ value.day, value.month, value.year });
}

pub const months = [_][]const u8{ "Jan", "Fev", "Mar", "Abr", "Mai", "Jun", "Jul", "Ago", "Set", "Out", "Nov", "Dez" };

/// "Dez/26".
pub fn short(scratch: Allocator, month: date.YearMonth) ![]const u8 {
    return std.fmt.allocPrint(scratch, "{s}/{d:0>2}", .{ months[month.month - 1], month.year % 100 });
}

/// "49,50%" of `part` in `whole`; 0,00% when `whole` is zero.
pub fn percent(scratch: Allocator, part: i64, whole: i64) ![]const u8 {
    const hundredths: i64 = if (whole == 0) 0 else @divTrunc(part * 10_000, whole);
    const sign: []const u8 = if (hundredths < 0) "-" else "";
    const size = @abs(hundredths);
    return std.fmt.allocPrint(scratch, "{s}{d},{d:0>2}%", .{ sign, size / 100, size % 100 });
}

/// A line kept from one frame to the next (what a refusal said): the scratch is gone by the next frame.
pub const Note = struct {
    buffer: [240]u8 = undefined,
    len: u8 = 0,

    pub fn set(self: *Note, line: []const u8) void {
        const size = @min(line.len, self.buffer.len);
        @memcpy(self.buffer[0..size], line[0..size]);
        self.len = @intCast(size);
    }

    pub fn text(self: *const Note) []const u8 {
        return self.buffer[0..self.len];
    }
};
