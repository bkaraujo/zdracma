// imports: 14
//! What every screen gets on each frame: the book, the period of the top bar, today, the top bar's action and the
//! search; and small helpers to show money and names.
const std = @import("std");
const Allocator = std.mem.Allocator;

const i18n = @import("commons/i18n.zig");
const charts = @import("domain/ledger/chart.zig");
const ledgers = @import("domain/ledger/ledger.zig");
const date = @import("domain/shared/date.zig");
const ids = @import("domain/shared/id.zig");
const messages = @import("domain/shared/messages.zig");
const money = @import("domain/shared/money.zig");
const refusals = @import("domain/shared/refusal.zig");
const mirrors = @import("infrastructure/ui/screens/facade/mirror.zig");
const books = @import("infrastructure/ui/shell/book.zig");
const toasts = @import("infrastructure/ui/widgets/toast.zig");

pub const Context = struct {
    book: *books.Book,
    scratch: Allocator,
    period: date.YearMonth,
    today: date.Date,
    /// The time of the frame, in milliseconds of the platform's clock (what moves: a drawer coming in).
    now: i64 = 0,
    /// The top bar's action was pressed on this frame.
    acted: bool = false,
    /// Whether the times of this frame are worth a log: the user acted, or the screen is opening. The other frames (a
    /// move of the pointer) would flood it.
    timed: bool = false,
    search: []const u8 = "",
    /// Where the reports come from in the client mode; none in the others, which compute them.
    reports: ?@import("infrastructure/ui/screens/form/reported.zig").Source = null,
    /// Which opening of a screen this is: a report of the server is asked again each time.
    visit: u32 = 0,
    /// The messages of the refusals; without them a refusal shows its key.
    catalog: ?i18n.Catalog = null,
    /// The ledger as the facades keep it, where the app has one: the Plano de contas and, when the facades give the
    /// transactions, the Extrato show and write it.
    source: ?*mirrors.Mirror = null,
    /// The copy of `source` that `chart` and `ledger` answer: only on the screens that read it (`through`), whose ids are
    /// the ones of the facade.
    shown: ?*const ledgers.Ledger = null,
    /// The notices over the window: a refusal outside a form shows there, so the screen keeps its layout.
    notices: ?*toasts.Toasts = null,

    pub fn chart(self: *const Context) *const charts.Chart {
        return &self.ledger().chart;
    }

    pub fn ledger(self: *const Context) *const ledgers.Ledger {
        return self.shown orelse self.book.ledger();
    }

    /// Where the writes go, when they go through the facades.
    pub fn facade(self: *const Context) ?*mirrors.Mirror {
        return if (self.shown != null) self.source else null;
    }

    /// The context of a screen that reads the copy of the facades: `shown` is the copy, or null when there is none yet.
    /// The copy is listed again only at the start of the screen's `build`: the texts of a frame point into it, so
    /// nothing may replace it before the frame is drawn.
    pub fn through(self: *const Context) Context {
        var context = self.*;
        const source = context.source orelse return context;
        context.shown = if (source.ledger) |*kept| kept else null;
        return context;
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
        while (found.parentOf(account)) |parent| : (steps +|= 1) account = parent;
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

    /// What a screen refused outside a form, as a notice over the window: the screen does not make room for it.
    pub fn warn(self: *const Context, line: []const u8) void {
        const found = self.notices orelse return;
        found.push(line, self.now);
    }

    /// Whether `text` holds the search, ignoring case and accents ("pensao" finds "Pensão").
    pub fn matches(self: *const Context, text: []const u8) bool {
        if (self.search.len == 0) return true;
        var start: usize = 0;
        while (start < text.len) : (start += step(text[start..])) {
            if (startsWith(text[start..], self.search)) return true;
        }
        return false;
    }
};

/// The bytes of the first character of `text`; one for what is not valid UTF-8.
fn step(text: []const u8) usize {
    return next(text)[1];
}

/// The first character of `text` folded (lowercase, no accent), and its bytes. What is not valid UTF-8 is its first
/// byte, as it is, so the byte after a broken sequence is read on its own.
fn next(text: []const u8) struct { u21, usize } {
    const size = std.unicode.utf8ByteSequenceLength(text[0]) catch return .{ text[0], 1 };
    if (size > text.len) return .{ text[0], 1 };
    const point = std.unicode.utf8Decode(text[0..size]) catch return .{ text[0], 1 };
    return .{ fold(point), size };
}

/// Whether `text` starts with `prefix`, character by character, folded.
fn startsWith(text: []const u8, prefix: []const u8) bool {
    var at: usize = 0;
    var from: usize = 0;
    while (from < prefix.len) {
        if (at >= text.len) return false;
        const left = next(text[at..]);
        const right = next(prefix[from..]);
        if (left[0] != right[0]) return false;
        at += left[1];
        from += right[1];
    }
    return true;
}

/// Lowercase without the accent, for the letters of Latin-1; other characters in lowercase when ASCII.
fn fold(point: u21) u21 {
    if (point < 0x80) return std.ascii.toLower(@intCast(point));
    const lower: u21 = if (point >= 0xC0 and point <= 0xDE and point != 0xD7) point + 0x20 else point;
    return switch (lower) {
        0xE0...0xE5 => 'a',
        0xE7 => 'c',
        0xE8...0xEB => 'e',
        0xEC...0xEF => 'i',
        0xF1 => 'n',
        0xF2...0xF6, 0xF8 => 'o',
        0xF9...0xFC => 'u',
        0xFD, 0xFF => 'y',
        else => lower,
    };
}

pub fn cents(scratch: Allocator, value: i64) ![]const u8 {
    const moneys = @import("infrastructure/ui/widgets/money.zig");
    var buffer: moneys.Buffer = undefined;
    return scratch.dupe(u8, moneys.format(&buffer, value));
}

/// "15/12/2026".
pub fn day(scratch: Allocator, value: date.Date) ![]const u8 {
    return std.fmt.allocPrint(scratch, "{d:0>2}/{d:0>2}/{d}", .{ value.day, value.month, value.year });
}

pub const months = [_][]const u8{
    messages.text("widgets.month.short.1"),
    messages.text("widgets.month.short.2"),
    messages.text("widgets.month.short.3"),
    messages.text("widgets.month.short.4"),
    messages.text("widgets.month.short.5"),
    messages.text("widgets.month.short.6"),
    messages.text("widgets.month.short.7"),
    messages.text("widgets.month.short.8"),
    messages.text("widgets.month.short.9"),
    messages.text("widgets.month.short.10"),
    messages.text("widgets.month.short.11"),
    messages.text("widgets.month.short.12"),
};

/// "Dez/26".
pub fn short(scratch: Allocator, month: date.YearMonth) ![]const u8 {
    return std.fmt.allocPrint(scratch, "{s}/{d:0>2}", .{ months[month.month - 1], month.year % 100 });
}

/// "49,50%" of `part` in `whole`; 0,00% when `whole` is not above zero. The rounding is the server's (`Money.shareOf`).
pub fn percent(scratch: Allocator, part: i64, whole: i64) ![]const u8 {
    return share(scratch, money.Money.of(part).shareOf(.of(whole)));
}

/// "49,50%" of hundredths of a percent.
pub fn share(scratch: Allocator, hundredths: i64) ![]const u8 {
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
