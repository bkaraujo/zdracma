//! The methods of `Path`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("infrastructure/http/client/remote_report_facade/types.zig");
const Path = types.Path;

pub fn of(self: Path, comptime rest: []const u8, args: anytype) Allocator.Error![]const u8 {
    return std.fmt.allocPrint(self.arena, rest, args);
}
