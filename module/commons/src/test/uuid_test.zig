const std = @import("std");

const uuid = @import("uuid.zig");

const hex_digits = "0123456789abcdef";

test "has the 8-4-4-4-12 shape, in lower case hexadecimal" {
    const id = try uuid.v4(std.testing.allocator, std.testing.io);
    defer std.testing.allocator.free(id);

    try std.testing.expectEqual(36, id.len);
    for (id, 0..) |char, index| {
        switch (index) {
            8, 13, 18, 23 => try std.testing.expectEqual('-', char),
            else => try std.testing.expect(std.mem.indexOfScalar(u8, hex_digits, char) != null),
        }
    }
}

test "is version 4, variant 1" {
    const id = try uuid.v4(std.testing.allocator, std.testing.io);
    defer std.testing.allocator.free(id);

    try std.testing.expectEqual('4', id[14]);
    try std.testing.expect(std.mem.indexOfScalar(u8, "89ab", id[19]) != null);
}

test "does not repeat" {
    const first = try uuid.v4(std.testing.allocator, std.testing.io);
    defer std.testing.allocator.free(first);
    const second = try uuid.v4(std.testing.allocator, std.testing.io);
    defer std.testing.allocator.free(second);

    try std.testing.expect(!std.mem.eql(u8, first, second));
}

test "fails without memory" {
    try std.testing.expectError(error.OutOfMemory, uuid.v4(std.testing.failing_allocator, std.testing.io));
}
