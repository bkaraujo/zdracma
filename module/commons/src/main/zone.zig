//! The time zone of this device: how far its clock is from UTC at an instant. Read, with no library, from the file the
//! system keeps (`/etc/localtime`, TZif, RFC 8536), or as the variable `TZ` says: a name of the zone database, the path
//! of a file, or a rule (`<-03>3`, `EST5EDT,M3.2.0,M11.1.0`). What can't be read is UTC.
const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;

/// The text is not a rule of `TZ`.
pub const Error = error{Invalid};

/// Where the zone comes from: `TZ` and `TZDIR` of the environment, and the file of the system.
pub const Settings = struct {
    name: ?[]const u8 = null,
    folder: ?[]const u8 = null,
    local: []const u8 = "/etc/localtime",
};

/// Where the zone database is when `TZDIR` does not say.
const default_folder = "/usr/share/zoneinfo";
/// The largest files of the database have a few KiB.
const largest = 1 << 20;

/// The changes of the clock known so far and the rule for the ones to come; with neither, UTC.
pub const Zone = struct {
    table: ?std.Tz = null,
    /// After the last change of the table, or alone.
    rule: ?Rule = null,

    pub const utc: Zone = .{};

    /// Seconds to add to UTC at the instant `at`, in seconds since 1970-01-01.
    pub fn offset(self: Zone, at: i64) i32 {
        const table = self.table orelse return self.ruled(at, 0);
        const changes = table.transitions;
        if (changes.len == 0) return self.ruled(at, table.timetypes[0].offset);
        const last = changes[changes.len - 1];
        if (at >= last.ts) return self.ruled(at, last.timetype.offset);
        var found = table.timetypes[0].offset;
        for (changes) |change| {
            if (change.ts > at) break;
            found = change.timetype.offset;
        }
        return found;
    }

    fn ruled(self: Zone, at: i64, otherwise: i32) i32 {
        const rule = self.rule orelse return otherwise;
        return rule.offset(at);
    }
};

/// The zone of this device; what it holds is in `arena`.
pub fn load(io: Io, arena: Allocator, settings: Settings) Zone {
    const given = settings.name orelse return read(io, arena, settings.local) catch .utc;
    const name = if (std.mem.startsWith(u8, given, ":")) given[1..] else given;
    if (name.len == 0) return .utc;
    // An absolute name is a path of its own.
    const path = std.fs.path.resolve(arena, &.{ settings.folder orelse default_folder, name }) catch return .utc;
    return read(io, arena, path) catch .{ .rule = parseRule(name) catch return .utc };
}

fn read(io: Io, arena: Allocator, path: []const u8) !Zone {
    return parse(arena, try Io.Dir.cwd().readFileAlloc(io, path, arena, .limited(largest)));
}

/// The zone of the TZif file `bytes`.
pub fn parse(arena: Allocator, bytes: []const u8) !Zone {
    var reader: Io.Reader = .fixed(bytes);
    const table = try std.Tz.parse(arena, &reader);
    const footer = table.footer orelse return .{ .table = table };
    return .{ .table = table, .rule = try parseRule(footer) };
}

/// The offset all year, or two of them, each from its change on.
pub const Rule = struct {
    standard: i32,
    summer: ?Summer = null,

    /// The summer time: its offset from UTC, in seconds, and the changes into it and out of it.
    const Summer = struct { offset: i32, start: Change, end: Change };

    fn offset(self: Rule, at: i64) i32 {
        const summer = self.summer orelse return self.standard;
        const year = yearOf(at + self.standard);
        const start = summer.start.at(year) - self.standard;
        const end = summer.end.at(year) - summer.offset;
        // In the south the summer goes over the turn of the year.
        const inside = if (start < end) at >= start and at < end else at >= start or at < end;
        return if (inside) summer.offset else self.standard;
    }
};

/// A day of every year and the time of it, in seconds, by the clock before the change.
const Change = struct {
    day: Day,
    seconds: i32,

    fn at(self: Change, year: i64) i64 {
        return self.day.of(year) * std.time.s_per_day + self.seconds;
    }
};

/// The three ways POSIX names a day of the year.
const Day = union(enum) {
    /// A day of the week (0 is Sunday) of the week 1 to 4 of a month; 5 is the last one.
    month: struct { month: u8, week: u8, weekday: u8 },
    /// 1 to 365, never counting February 29.
    julian: u16,
    /// 0 to 365, counting it.
    ordinal: u16,

    /// Days since 1970-01-01.
    fn of(self: Day, year: i64) i64 {
        const first = daysTo(year);
        switch (self) {
            .ordinal => |day| return first + day,
            .julian => |day| return first + day - 1 + @intFromBool(isLeap(year) and day >= 60),
            .month => |found| {
                const start = first + before(year, found.month);
                // 1970-01-01 was a Thursday.
                const lead = @mod(found.weekday - @mod(start + 4, 7), 7);
                const day = start + lead + (@as(i64, found.week) - 1) * 7;
                return if (day < first + before(year, found.month + 1)) day else day - 7;
            },
        }
    }
};

fn isLeap(year: i64) bool {
    return @mod(year, 4) == 0 and (@mod(year, 100) != 0 or @mod(year, 400) == 0);
}

/// Days from 1970-01-01 to January 1st of `year`.
fn daysTo(year: i64) i64 {
    const past = year - 1;
    return past * 365 + @divFloor(past, 4) - @divFloor(past, 100) + @divFloor(past, 400) - 719_162;
}

/// Days of `year` before its `month`; 13 is the whole year.
fn before(year: i64, month: u8) i64 {
    const sums = [_]u16{ 0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334, 365 };
    return @as(i64, sums[month - 1]) + @intFromBool(month > 2 and isLeap(year));
}

fn yearOf(seconds: i64) i64 {
    const day = @divFloor(seconds, std.time.s_per_day);
    // Over by the leap days: one year at most, for the next thousand.
    var year = 1970 + @divFloor(day, 365);
    while (daysTo(year) > day) year -= 1;
    return year;
}

/// The rule of `TZ` (POSIX): the name and the offset of the standard time, west of UTC positive; then, where there is a
/// summer time, its name, its offset (an hour more without it), and when it starts and ends.
pub fn parseRule(text: []const u8) Error!Rule {
    var parser: Parser = .{ .text = text };
    try parser.name();
    const standard = -try parser.time(24);
    if (parser.done()) return .{ .standard = standard };
    try parser.name();
    const own = !parser.done() and parser.peek() != ',';
    const summer = if (own) -try parser.time(24) else standard + 3600;
    // Without them, the ones of the United States, as every system does.
    if (parser.done()) parser = .{ .text = ",M3.2.0,M11.1.0" };
    const start = try parser.change();
    const end = try parser.change();
    if (!parser.done()) return error.Invalid;
    return .{ .standard = standard, .summer = .{ .offset = summer, .start = start, .end = end } };
}

/// Reads the pieces of a rule of `TZ`, from left to right.
const Parser = struct {
    text: []const u8,
    at: usize = 0,

    fn done(self: *const Parser) bool {
        return self.at >= self.text.len;
    }

    /// The next character; zero at the end.
    fn peek(self: *const Parser) u8 {
        return if (self.done()) 0 else self.text[self.at];
    }

    fn skip(self: *Parser, char: u8) bool {
        if (self.peek() != char) return false;
        self.at += 1;
        return true;
    }

    fn name(self: *Parser) Error!void {
        if (self.skip('<')) {
            self.at = (std.mem.indexOfScalarPos(u8, self.text, self.at, '>') orelse return error.Invalid) + 1;
            return;
        }
        const start = self.at;
        while (std.ascii.isAlphabetic(self.peek())) self.at += 1;
        if (self.at - start < 3) return error.Invalid;
    }

    fn number(self: *Parser, least: u16, most: u16) Error!u16 {
        const start = self.at;
        while (std.ascii.isDigit(self.peek())) self.at += 1;
        const value = std.fmt.parseInt(u16, self.text[start..self.at], 10) catch return error.Invalid;
        return if (value < least or value > most) error.Invalid else value;
    }

    /// Hours, up to `most`, with their minutes and seconds when given, and a sign.
    fn time(self: *Parser, most: u16) Error!i32 {
        const negative = self.skip('-');
        if (!negative) _ = self.skip('+');
        var seconds: i32 = @as(i32, try self.number(0, most)) * 3600;
        if (self.skip(':')) seconds += @as(i32, try self.number(0, 59)) * 60;
        if (self.skip(':')) seconds += try self.number(0, 59);
        return if (negative) -seconds else seconds;
    }

    fn change(self: *Parser) Error!Change {
        if (!self.skip(',')) return error.Invalid;
        const found = try self.day();
        return .{ .day = found, .seconds = if (self.skip('/')) try self.time(167) else 2 * 3600 };
    }

    fn day(self: *Parser) Error!Day {
        if (self.skip('J')) return .{ .julian = try self.number(1, 365) };
        if (!self.skip('M')) return .{ .ordinal = try self.number(0, 365) };
        const month = try self.number(1, 12);
        if (!self.skip('.')) return error.Invalid;
        const week = try self.number(1, 5);
        if (!self.skip('.')) return error.Invalid;
        return .{ .month = .{ .month = @intCast(month), .week = @intCast(week), .weekday = @intCast(try self.number(0, 6)) } };
    }
};
