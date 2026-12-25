const std = @import("std");

test "gives the message of a key and fills its placeholders" {
    const messages = @import("domain/shared/messages.zig");
    try std.testing.expectEqualStrings("Cancelar", messages.text("ui.common.cancel"));
    const filled = try messages.fill(std.testing.allocator, "project.not_found", &.{.{ .name = "id", .value = .{ .number = 7 } }});
    defer std.testing.allocator.free(filled);
    try std.testing.expectEqualStrings("Projeto não encontrado 7", filled);
}

test "filling a message without memory says so and leaks nothing" {
    const filling = struct {
        fn run(gpa: std.mem.Allocator) !void {
            const messages = @import("domain/shared/messages.zig");
            gpa.free(try messages.fill(gpa, "project.not_found", &.{.{ .name = "id", .value = .{ .number = 7 } }}));
        }
    };
    try std.testing.checkAllAllocationFailures(std.testing.allocator, filling.run, .{});
}
