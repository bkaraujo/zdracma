const std = @import("std");
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualDeep = std.testing.expectEqualDeep;
const expectEqualSlices = std.testing.expectEqualSlices;
const expectError = std.testing.expectError;

const protobuf = @import("protobuf.zig");

// The messages of the encoding page of the protobuf documentation.
const Test1 = struct {
    a: i32 = 0,
    pub const protobuf = .{ .a = 1 };
};
const Test2 = struct {
    b: []const u8 = "",
    pub const protobuf = .{ .b = .{ 2, .string } };
};
const Test3 = struct {
    c: Test1 = .{},
    pub const protobuf = .{ .c = 3 };
};
const Test4 = struct {
    d: ?[]const u8 = null,
    e: []const i32 = &.{},
    pub const protobuf = .{ .d = .{ 1, .string }, .e = 4 };
};

const Color = enum(i32) { none = 0, red = 1, blue = 2, gone = -1 };

const Inner = struct {
    value: u32 = 0,
    text: []const u8 = "",
    pub const protobuf = .{ .value = 1, .text = .{ 2, .string } };
};

const Choice = union(enum) { word: []const u8, count: u64, inner: Inner };

/// Every kind of field, declared out of the order of their numbers.
const All = struct {
    choice: Choice = .{ .word = "" },
    flag: bool = false,
    small: u8 = 0,
    signed: i16 = 0,
    big: i64 = 0,
    fixed32: u32 = 0,
    sfixed64: i64 = 0,
    sfixed32: i32 = 0,
    single: f32 = 0,
    double: f64 = 0,
    color: Color = .none,
    blob: []const u8 = "",
    id: [4]u8 = @splat(0),
    inner: Inner = .{},
    maybe_int: ?i32 = null,
    maybe_inner: ?Inner = null,
    maybe_text: ?[]const u8 = null,
    numbers: []const i64 = &.{},
    floats: []const f64 = &.{},
    words: []const []const u8 = &.{},
    inners: []const Inner = &.{},
    maybe_choice: ?Choice = null,
    colors: []const Color = &.{},
    sint32: i32 = 0,

    pub const protobuf = .{
        .flag = 1,
        .small = 2,
        .signed = .{ 3, .sint },
        .big = 4,
        .fixed32 = .{ 5, .fixed },
        .sfixed64 = .{ 6, .fixed },
        .sfixed32 = .{ 7, .fixed },
        .single = 8,
        .double = 9,
        .color = 10,
        .blob = 11,
        .id = 12,
        .inner = 13,
        .maybe_int = 14,
        .maybe_inner = 15,
        .maybe_text = .{ 16, .string },
        .numbers = .{ 17, .sint },
        .floats = 18,
        .words = .{ 19, .string },
        .inners = 20,
        .choice = .{ .word = .{ 21, .string }, .count = 22, .inner = 23 },
        .maybe_choice = .{ .word = 24, .count = .{ 25, .fixed }, .inner = 26 },
        .colors = 27,
        .sint32 = .{ 28, .sint },
    };
};

const full: All = .{
    .choice = .{ .inner = .{ .value = 7, .text = "sete" } },
    .flag = true,
    .small = 255,
    .signed = -300,
    .big = -2,
    .fixed32 = 0xdeadbeef,
    .sfixed64 = -5,
    .sfixed32 = -6,
    .single = 1.5,
    .double = -0.0,
    .color = .gone,
    .blob = &.{ 0, 0xff },
    .id = .{ 1, 2, 3, 4 },
    .inner = .{ .value = 1 },
    .maybe_int = 0,
    .maybe_inner = .{},
    .maybe_text = "",
    .numbers = &.{ 0, -1, std.math.minInt(i64), std.math.maxInt(i64) },
    .floats = &.{ 1, -2.25 },
    .words = &.{ "um", "", "três" },
    .inners = &.{ .{}, .{ .value = 3, .text = "c" } },
    .maybe_choice = .{ .count = 9 },
    .colors = &.{ .red, .none, .gone },
    .sint32 = std.math.minInt(i32),
};

var buffer: [4096]u8 = undefined;

fn encoded(message: anytype) ![]const u8 {
    var w: std.Io.Writer = .fixed(&buffer);
    try protobuf.encode(&w, message);
    try expectEqual(w.buffered().len, protobuf.encodedSize(message));
    return w.buffered();
}

fn decoded(comptime T: type, arena: std.mem.Allocator, bytes: []const u8) protobuf.DecodeError!T {
    return protobuf.decode(T, arena, bytes, .{});
}

test "the examples of the protobuf documentation" {
    try expectEqualSlices(u8, &.{ 0x08, 0x96, 0x01 }, try encoded(Test1{ .a = 150 }));
    try expectEqualSlices(u8, &.{ 0x12, 0x07, 't', 'e', 's', 't', 'i', 'n', 'g' }, try encoded(Test2{ .b = "testing" }));
    try expectEqualSlices(u8, &.{ 0x1a, 0x03, 0x08, 0x96, 0x01 }, try encoded(Test3{ .c = .{ .a = 150 } }));
    try expectEqualSlices(u8, &.{ 0x0a, 0x05, 'h', 'e', 'l', 'l', 'o', 0x22, 0x06, 0x03, 0x8e, 0x02, 0x9e, 0xa7, 0x05 }, try encoded(Test4{ .d = "hello", .e = &.{ 3, 270, 86942 } }));
    // A negative int32 takes 10 bytes, sign-extended.
    try expectEqualSlices(u8, &.{ 0x08, 0xfe, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x01 }, try encoded(Test1{ .a = -2 }));

    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try expectEqual(150, (try decoded(Test1, a, &.{ 0x08, 0x96, 0x01 })).a);
    try expectEqual(-2, (try decoded(Test1, a, &.{ 0x08, 0xfe, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x01 })).a);
    try std.testing.expectEqualStrings("testing", (try decoded(Test2, a, &.{ 0x12, 0x07, 't', 'e', 's', 't', 'i', 'n', 'g' })).b);
    try expectEqual(150, (try decoded(Test3, a, &.{ 0x1a, 0x03, 0x08, 0x96, 0x01 })).c.a);
    const four = try decoded(Test4, a, &.{ 0x0a, 0x05, 'h', 'e', 'l', 'l', 'o', 0x22, 0x06, 0x03, 0x8e, 0x02, 0x9e, 0xa7, 0x05 });
    try std.testing.expectEqualStrings("hello", four.d.?);
    try expectEqualSlices(i32, &.{ 3, 270, 86942 }, four.e);
}

test "every kind of field goes and comes back" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const bytes = try encoded(full);
    try expectEqualDeep(full, try decoded(All, arena.allocator(), bytes));
}

test "defaults are left out, in the order of the numbers" {
    // Only what has presence: the fixed-size bytes, the nested message and the oneof.
    try expectEqualSlices(u8, &.{ 0x62, 0x04, 0, 0, 0, 0, 0x6a, 0x00, 0xaa, 0x01, 0x00 }, try encoded(All{}));
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try expectEqualDeep(All{}, try decoded(All, arena.allocator(), &.{ 0xaa, 0x01, 0x00 }));
}

test "the same value gives the same bytes" {
    const first = try std.testing.allocator.dupe(u8, try encoded(full));
    defer std.testing.allocator.free(first);
    try expectEqualSlices(u8, first, try encoded(full));
}

test "sint, fixed and floats on the wire" {
    const Numbers = struct {
        s: i32 = 0,
        f: u64 = 0,
        g: f32 = 0,
        pub const protobuf = .{ .s = .{ 1, .sint }, .f = .{ 2, .fixed }, .g = 3 };
    };
    try expectEqualSlices(u8, &.{ 0x08, 0x03, 0x11, 1, 0, 0, 0, 0, 0, 0, 0, 0x1d, 0, 0, 0xc0, 0x3f }, try encoded(Numbers{ .s = -2, .f = 1, .g = 1.5 }));
}

test "an unknown field is passed over" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    // Fields 2 (varint), 3 (i64), 4 (len) and 5 (i32), unknown to Test1, around its field 1.
    const bytes = [_]u8{ 0x10, 0x01, 0x19 } ++ @as([8]u8, @splat(0)) ++ [_]u8{ 0x22, 0x01, 'x', 0x08, 0x2a, 0x2d, 0, 0, 0, 0 };
    try expectEqual(42, (try decoded(Test1, arena.allocator(), &bytes)).a);
}

test "the last value of a field wins, nested messages merge" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try expectEqual(2, (try decoded(Test1, a, &.{ 0x08, 0x01, 0x08, 0x02 })).a);
    // `inner` (13) in two parts: value 5, then text "x"; `maybe_inner` (15) too.
    const bytes = [_]u8{ 0x6a, 0x02, 0x08, 0x05, 0x6a, 0x03, 0x12, 0x01, 'x', 0x7a, 0x02, 0x08, 0x01, 0x7a, 0x02, 0x08, 0x02, 0xaa, 0x01, 0x00 };
    const all = try decoded(All, a, &bytes);
    try expectEqualDeep(Inner{ .value = 5, .text = "x" }, all.inner);
    try expectEqualDeep(Inner{ .value = 2 }, all.maybe_inner.?);
    // The last member of a oneof wins.
    const choice = try decoded(All, a, &.{ 0xb0, 0x01, 0x07, 0xaa, 0x01, 0x01, 'y' });
    try expectEqualDeep(Choice{ .word = "y" }, choice.choice);
}

test "a repeated scalar is read packed or not" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    // 4, unpacked, then packed 5 and 6, then 7 unpacked.
    const four = try decoded(Test4, arena.allocator(), &.{ 0x20, 0x04, 0x22, 0x02, 0x05, 0x06, 0x20, 0x07 });
    try expectEqualSlices(i32, &.{ 4, 5, 6, 7 }, four.e);
    // Fixed values, packed and not.
    const all = try decoded(All, arena.allocator(), &([_]u8{ 0x91, 0x01 } ++ std.mem.toBytes(@as(f64, 1)) ++ [_]u8{ 0x92, 0x01, 0x08 } ++ std.mem.toBytes(@as(f64, 2)) ++ [_]u8{ 0xaa, 0x01, 0x00 }));
    try expectEqualSlices(f64, &.{ 1, 2 }, all.floats);
}

test "a oneof that is not optional must come" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try expectError(error.MissingField, decoded(All, arena.allocator(), &.{}));
}

test "hostile input fails with an error" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    // Known field with another wire type.
    try expectError(error.WrongType, decoded(Test1, a, &.{ 0x0a, 0x00 }));
    try expectError(error.WrongType, decoded(Test2, a, &.{ 0x10, 0x00 }));
    try expectError(error.WrongType, decoded(Test3, a, &.{ 0x18, 0x00 }));
    // A number that does not fit.
    try expectError(error.OutOfRange, decoded(Test1, a, &.{ 0x08, 0x80, 0x80, 0x80, 0x80, 0x10 }));
    try expectError(error.OutOfRange, decoded(All, a, &.{ 0xaa, 0x01, 0x00, 0x10, 0x80, 0x02 }));
    // A sint32 past 32 bits.
    try expectError(error.OutOfRange, decoded(All, a, &.{ 0xaa, 0x01, 0x00, 0xe0, 0x01, 0x80, 0x80, 0x80, 0x80, 0x10 }));
    // An enum value the enum does not have.
    try expectError(error.InvalidEnum, decoded(All, a, &.{ 0xaa, 0x01, 0x00, 0x50, 0x09 }));
    // Text that is not UTF-8.
    try expectError(error.InvalidUtf8, decoded(Test2, a, &.{ 0x12, 0x01, 0xff }));
    // Bytes of the wrong size for an array.
    try expectError(error.Malformed, decoded(All, a, &.{ 0xaa, 0x01, 0x00, 0x62, 0x03, 1, 2, 3 }));
    // A packed run of fixed values cut in the middle.
    try expectError(error.Malformed, decoded(All, a, &.{ 0xaa, 0x01, 0x00, 0x92, 0x01, 0x03, 0, 0, 0 }));
    // A packed run of varints cut in the middle.
    try expectError(error.Truncated, decoded(Test4, a, &.{ 0x22, 0x02, 0x05, 0x86 }));
    // A length past the end.
    try expectError(error.Truncated, decoded(Test2, a, &.{ 0x12, 0x05, 'a' }));
    // Too large, too deep.
    try expectError(error.TooLarge, protobuf.decode(Test1, a, &.{ 0x08, 0x01 }, .{ .max_bytes = 1 }));
    try expectError(error.TooDeep, protobuf.decode(Test3, a, &.{ 0x1a, 0x00 }, .{ .max_depth = 0 }));
}

test "a list of empty messages takes no more memory than its bytes allow" {
    const Item = struct {
        a: []const u8 = "",
        b: []const u8 = "",
        c: []const u8 = "",
        d: ?u64 = null,
        e: ?u64 = null,
        pub const protobuf = .{ .a = 1, .b = 2, .c = 3, .d = 4, .e = 5 };
    };
    const List = struct {
        items: []const Item = &.{},
        pub const protobuf = .{ .items = 1 };
    };
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const bytes = try a.alloc(u8, 2_000_000);
    for (bytes, 0..) |*byte, i| byte.* = if (i % 2 == 0) 0x0a else 0;
    // A million items of 80 bytes.
    try expectError(error.TooLarge, protobuf.decode(List, a, bytes, .{}));
    const few = try protobuf.decode(List, a, bytes[0..2000], .{});
    try std.testing.expectEqual(1000, few.items.len);
    try expectError(error.TooLarge, protobuf.decode(List, a, bytes[0..2000], .{ .memory_base = 0 }));
}

test "the parts of a message joined at each depth count as memory" {
    const limits: protobuf.Limits = .{ .memory_base = 2, .memory_per_byte = 0 };
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const twice = [_]u8{ 0x1a, 0x02, 0x08, 0x01, 0x1a, 0x02, 0x08, 0x02 };
    try std.testing.expectEqual(2, (try decoded(Test3, arena.allocator(), &twice)).c.a);
    try expectError(error.TooLarge, protobuf.decode(Test3, arena.allocator(), &twice, limits));
}

test "every cut of a message fails or reads a prefix, never panics" {
    const bytes = try std.testing.allocator.dupe(u8, try encoded(full));
    defer std.testing.allocator.free(bytes);
    for (0..bytes.len) |end| {
        var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
        defer arena.deinit();
        _ = decoded(All, arena.allocator(), bytes[0..end]) catch continue;
    }
}

test "random bytes fail with an error, never a panic" {
    var random: std.Random.DefaultPrng = .init(0x5eed);
    var input: [64]u8 = undefined;
    for (0..20_000) |_| {
        random.fill(&input);
        const length = random.random().uintAtMost(usize, input.len);
        var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
        defer arena.deinit();
        _ = decoded(All, arena.allocator(), input[0..length]) catch continue;
    }
}

test "random flips of a valid message fail with an error, never a panic" {
    const bytes = try std.testing.allocator.dupe(u8, try encoded(full));
    defer std.testing.allocator.free(bytes);
    var random: std.Random.DefaultPrng = .init(0xf11b);
    for (0..20_000) |_| {
        const copy = try std.testing.allocator.dupe(u8, bytes);
        defer std.testing.allocator.free(copy);
        copy[random.random().uintLessThan(usize, copy.len)] ^= @as(u8, 1) << random.random().int(u3);
        var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
        defer arena.deinit();
        _ = decoded(All, arena.allocator(), copy) catch continue;
    }
}

test "text that is not UTF-8 is not written" {
    try expectError(error.InvalidUtf8, encoded(Test2{ .b = &.{0xff} }));
}

test "without memory, decoding fails" {
    try expectError(error.OutOfMemory, decoded(Test4, std.testing.failing_allocator, &.{ 0x22, 0x01, 0x05 }));
}
