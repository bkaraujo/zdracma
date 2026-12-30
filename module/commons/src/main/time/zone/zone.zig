//! Finding the zone of this device, and its offset at an instant.
const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;

const parseRule = @import("time/zone/rule_parser.zig").parseRule;
const types = @import("time/zone/types.zig");
const Zone = types.Zone;

/// Where the zone database is when `TZDIR` does not say.
const default_folder = "/usr/share/zoneinfo";
/// The largest files of the database have a few KiB.
const largest = 1 << 20;

/// Seconds to add to UTC at the instant `at`, in seconds since 1970-01-01.
pub fn offset(self: Zone, at: i64) i32 {
    const table = self.table orelse return ruled(self, at, 0);
    const changes = table.transitions;
    if (changes.len == 0) return ruled(self, at, table.timetypes[0].offset);
    const last = changes[changes.len - 1];
    if (at >= last.ts) return ruled(self, at, last.timetype.offset);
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

/// The zone of this device; what it holds is in `arena`.
pub fn load(io: Io, arena: Allocator, settings: types.Settings) Zone {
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
