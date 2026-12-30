const std = @import("std");

const serializer = @import("serializer.zig");

/// An emitter that plays the events of a script, to feed the processors out of order too.
const Script = struct {
    steps: []const Step,

    const Step = union(enum) { start_map, key: []const u8, end_map, start_list, end_list, scalar: serializer.Scalar };

    pub fn emit(self: Script, p: serializer.Processor) serializer.Error!void {
        for (self.steps) |step| switch (step) {
            .start_map => try p.startMap(),
            .key => |k| try p.key(k),
            .end_map => try p.endMap(),
            .start_list => try p.startList(),
            .end_list => try p.endList(),
            .scalar => |s| try p.scalar(s),
        };
    }
};

fn build(steps: []const Script.Step, repeated: serializer.Repeated) serializer.Error!?serializer.Value {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const result = try serializer.build(arena.allocator(), Script{ .steps = steps }, repeated);
    // The tree dies with the arena: only its shape is checked here.
    return if (result) |v| shape(v) else null;
}

fn shape(v: serializer.Value) serializer.Value {
    return switch (v) {
        .list, .map => .null,
        else => v,
    };
}

test "an empty document has no tree" {
    try std.testing.expectEqual(null, try build(&.{}, .replace));
}

test "a scalar is a document" {
    const v = (try build(&.{.{ .scalar = .{ .int = 7 } }}, .replace)).?;
    try std.testing.expectEqual(7, v.int);
}

test "every scalar kind becomes a value" {
    try std.testing.expectEqual(serializer.Value.null, serializer.Value.of(.null));
    try std.testing.expect(serializer.Value.of(.{ .boolean = true }).boolean);
    try std.testing.expectEqual(2, serializer.Value.of(.{ .int = 2 }).int);
    try std.testing.expectEqual(1.5, serializer.Value.of(.{ .float = 1.5 }).float);
    try std.testing.expectEqualStrings("a", serializer.Value.of(.{ .string = "a" }).string);
}

test "a map keeps the order of its keys and a list its items" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const doc = Script{ .steps = &.{
        .start_map,         .{ .key = "b" },           .{ .scalar = .{ .int = 1 } },
        .{ .key = "a" },    .start_list,               .{ .scalar = .null },
        .{ .scalar = .{ .boolean = false } },          .end_list,
        .end_map,
    } };
    const v = (try serializer.build(arena.allocator(), doc, .replace)).?;
    try std.testing.expectEqualStrings("b", v.map[0].key);
    try std.testing.expectEqualStrings("a", v.map[1].key);
    try std.testing.expectEqual(2, v.map[1].value.list.len);
    try std.testing.expectEqual(1, v.get("b").?.int);
    try std.testing.expectEqual(null, v.get("c"));
    try std.testing.expectEqual(null, v.map[0].value.get("b"));
}

test "a repeated key replaces or collects" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const steps: []const Script.Step = &.{
        .start_map,      .{ .key = "x" }, .{ .scalar = .{ .int = 1 } },
        .{ .key = "x" }, .{ .scalar = .{ .int = 2 } }, .{ .key = "y" },
        .{ .scalar = .null },                          .{ .key = "x" },
        .{ .scalar = .{ .int = 3 } },                  .{ .key = "y" },
        .{ .scalar = .null },                          .end_map,
    };
    const replaced = (try serializer.build(arena.allocator(), Script{ .steps = steps }, .replace)).?;
    try std.testing.expectEqual(3, replaced.get("x").?.int);
    const collected = (try serializer.build(arena.allocator(), Script{ .steps = steps }, .collect)).?;
    try std.testing.expectEqual(3, collected.get("x").?.list.len);
    try std.testing.expectEqual(3, collected.get("x").?.list[2].int);
    try std.testing.expectEqual(2, collected.map.len);
    try std.testing.expectEqual(2, collected.get("y").?.list.len);
}

test "events out of order are refused" {
    const bad = [_][]const Script.Step{
        &.{.{ .key = "a" }},
        &.{ .start_list, .{ .key = "a" } },
        &.{ .start_map, .{ .key = "a" }, .{ .key = "b" } },
        &.{ .start_map, .{ .key = "a" }, .end_map },
        &.{ .start_map, .{ .scalar = .null } },
        &.{ .start_map, .end_list },
        &.{.end_list},
        &.{.end_map},
        &.{ .start_list, .end_map },
        &.{ .{ .scalar = .null }, .{ .scalar = .null } },
        &.{.start_map},
    };
    for (bad) |steps| try std.testing.expectError(error.OutOfOrder, build(steps, .replace));
}

test "running out of memory is reported" {
    const doc = Script{ .steps = &.{ .start_map, .{ .key = "a" }, .{ .scalar = .null }, .end_map } };
    try std.testing.expectError(error.OutOfMemory, serializer.build(std.testing.failing_allocator, doc, .replace));
}

const Point = struct { x: i32, y: ?f32 };
const Color = enum { red, green };

test "zig values are emitted as documents" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const point: Point = .{ .x = 3, .y = null };
    const value = .{ .point = &point, .color = Color.green, .tags = [_][]const u8{ "a", "b" }, .ok = true, .n = null, .w = @as(?f64, 2.5), .tuple = .{ 1, "t" } };
    const v = (try serializer.build(arena.allocator(), serializer.valueOf(value), .replace)).?;
    try std.testing.expectEqual(3, v.get("point").?.get("x").?.int);
    try std.testing.expectEqual(serializer.Value.null, v.get("point").?.get("y").?);
    try std.testing.expectEqualStrings("green", v.get("color").?.string);
    try std.testing.expectEqual(2, v.get("tags").?.list.len);
    try std.testing.expect(v.get("ok").?.boolean);
    try std.testing.expectEqual(serializer.Value.null, v.get("n").?);
    try std.testing.expectEqual(2.5, v.get("w").?.float);
    try std.testing.expectEqualStrings("t", v.get("tuple").?.list[1].string);
    const slice: []const i64 = &.{ 1, 2 };
    const list = (try serializer.build(arena.allocator(), serializer.valueOf(slice), .replace)).?;
    try std.testing.expectEqual(2, list.list[1].int);
    const again = (try serializer.build(arena.allocator(), serializer.valueOf(v), .replace)).?;
    try std.testing.expectEqualStrings("green", again.get("color").?.string);
}
