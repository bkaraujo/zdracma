const std = @import("std");
const messages = @import("domain/messages.zig");

pub fn main(init: std.process.Init) !void {
    const catalog = try messages.load(init.gpa, init.io, init.environ_map.get("DRACMA_CONFIG"));
    defer catalog.deinit(init.gpa);
    std.debug.print("server\n", .{});
}
