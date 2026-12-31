//! Writes the values of the health: counts, shares, times and sizes, with the separators and the words of the language.
const std = @import("std");
const Allocator = std.mem.Allocator;

const NoticeLevel = @import("application/admin/health/types.zig").NoticeLevel;
const i18n = @import("commons/i18n.zig");
const messages = @import("domain/shared.zig").messages;

pub fn name(self: NoticeLevel) []const u8 {
    return switch (self) {
        .warning => messages.text("health.notice.warning"),
        .failure => messages.text("health.notice.failure"),
    };
}

pub fn orDash(text: []const u8) []const u8 {
    return if (text.len == 0) "—" else text;
}

pub fn count(scratch: Allocator, value: u32) ![]const u8 {
    return std.fmt.allocPrint(scratch, "{d}", .{value});
}

/// `3 de 10`.
pub fn of(scratch: Allocator, used: u32, capacity: u32) ![]const u8 {
    return messages.fill(scratch, "health.of", &.{
        .{ .name = "used", .value = .{ .plain = used } },
        .{ .name = "capacity", .value = .{ .plain = capacity } },
    });
}

/// `3 de 10 (30,00%)`.
pub fn part(scratch: Allocator, used: u32, capacity: u32) ![]const u8 {
    return messages.fill(scratch, "health.share", &.{
        .{ .name = "used", .value = .{ .plain = used } },
        .{ .name = "capacity", .value = .{ .plain = capacity } },
        .{ .name = "percent", .value = .{ .text = try percent(scratch, used, capacity) } },
    });
}

/// `49,50%`; `0,00%` of nothing.
pub fn percent(scratch: Allocator, part_of: u32, whole: u32) ![]const u8 {
    const hundredths = if (whole == 0) 0 else @divTrunc(@as(i64, part_of) * 10_000 + whole / 2, whole);
    return std.fmt.allocPrint(scratch, "{s}%", .{try decimal(scratch, hundredths)});
}

/// `0,84 ms` from microseconds.
pub fn milliseconds(scratch: Allocator, micros: i64) ![]const u8 {
    return std.fmt.allocPrint(scratch, "{s} ms", .{try decimal(scratch, @divTrunc(micros + 5, 10))});
}

/// `182,40 MiB` from bytes.
pub fn mebibytes(scratch: Allocator, bytes: u64) ![]const u8 {
    const hundredths: i64 = @intCast(@min((bytes * 100 + (1 << 19)) >> 20, std.math.maxInt(i64)));
    return std.fmt.allocPrint(scratch, "{s} MiB", .{try decimal(scratch, hundredths)});
}

/// `2 d 4 h 12 min`; under a minute, `menos de 1 min`.
pub fn duration(scratch: Allocator, ms: i64) ![]const u8 {
    const total_minutes = @divTrunc(@max(ms, 0), std.time.ms_per_min);
    if (total_minutes == 0) return messages.text("health.duration.short");
    const days = @divTrunc(total_minutes, 24 * 60);
    const hours = @divTrunc(@mod(total_minutes, 24 * 60), 60);
    const mins = @mod(total_minutes, 60);
    const args = [_]i18n.Arg{
        .{ .name = "days", .value = .{ .plain = @intCast(@min(days, std.math.maxInt(u32))) } },
        .{ .name = "hours", .value = .{ .plain = @intCast(hours) } },
        .{ .name = "minutes", .value = .{ .plain = @intCast(mins) } },
    };
    if (days > 0) return messages.fill(scratch, "health.duration.days", &args);
    if (hours > 0) return messages.fill(scratch, "health.duration.hours", &args);
    return messages.fill(scratch, "health.duration.minutes", &args);
}

/// `1.240,00` from hundredths, with the separators of the language.
pub fn decimal(scratch: Allocator, hundredths: i64) ![]const u8 {
    var out: std.Io.Writer.Allocating = .init(scratch);
    if (hundredths < 0) try out.writer.writeByte('-');
    try i18n.format.amount(&out.writer, messages.portuguese, @abs(hundredths));
    return out.written();
}
