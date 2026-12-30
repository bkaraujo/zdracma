const std = @import("std");

const json = @import("lang/json.zig");
const serializer = @import("serializer.zig");

const sample =
    \\{"server": {"host": " h ", "port": 8080, "ratio": 0.5, "on": "TRUE", "ports": [{"number": 1}, {"number": 2}], "nothing": null},
    \\ "br.commons": {"level": "warn"}, "list": [1, "2", 3.0], "str": "12", "big": 3000000000, "frac": 1.5, "empty": {}, "none": []}
;

fn load(arena: *std.heap.ArenaAllocator, policy: serializer.Policy) !serializer.Document {
    return serializer.Document.of(try json.parse(arena.allocator(), sample), policy);
}

test "paths walk maps and lists, and keys may hold dots" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const d = try load(&arena, .wire);
    try std.testing.expectEqual(2, d.find("server.ports.1.number").?.int);
    try std.testing.expectEqualStrings("warn", d.find("br.commons.level").?.string);
    try std.testing.expectEqualStrings("warn", d.subtree("br.commons").?.find("level").?.string);
    try std.testing.expect(d.find("") != null);
    try std.testing.expect(d.contains("server.nothing"));
    try std.testing.expect(!d.contains("server.missing"));
    try std.testing.expect(!d.contains("server.ports.2"));
    try std.testing.expect(!d.contains("server.ports.x"));
    try std.testing.expect(!d.contains("server.port.deeper"));
    try std.testing.expect(!d.contains("brx.commons"));
    try std.testing.expect(!d.contains("br.commonsx"));
    try std.testing.expect(!d.contains("br.commons.nope"));
    try std.testing.expect(!d.contains("list.0.x"));
    try std.testing.expect(d.subtree("nope") == null);
}

test "emptiness" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const d = try load(&arena, .wire);
    try std.testing.expect(serializer.Document.of(null, .wire).isEmpty());
    try std.testing.expect(d.subtree("empty").?.isEmpty());
    try std.testing.expect(d.subtree("none").?.isEmpty());
    try std.testing.expect(!d.isEmpty());
    try std.testing.expect(!d.subtree("str").?.isEmpty());
    try std.testing.expect(!serializer.Document.of(null, .wire).contains("a"));
}

test "keys and lists" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const d = try load(&arena, .wire);
    try std.testing.expectEqual(8, (try d.keys(a)).len);
    try std.testing.expectEqualStrings("server", (try d.keys(a))[0]);
    try std.testing.expectEqual(0, (try d.subtree("list").?.keys(a)).len);
    try std.testing.expectEqual(0, (try serializer.Document.of(null, .wire).keys(a)).len);
    const ports = try d.list(a, "server.ports");
    try std.testing.expectEqual(2, ports.len);
    try std.testing.expectEqual(2, try ports[1].asInt(i32, "number", 0));
    try std.testing.expectEqual(0, (try d.list(a, "str")).len);
    try std.testing.expectEqual(0, (try d.list(a, "nope")).len);
}

test "scalars are coerced, with defaults" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const d = try load(&arena, .config);
    try std.testing.expectEqualStrings("h", (try d.asString(a, "server.host")).?);
    try std.testing.expectEqualStrings("8080", (try d.asString(a, "server.port")).?);
    try std.testing.expectEqualStrings("0.5", (try d.asString(a, "server.ratio")).?);
    try std.testing.expectEqual(null, try d.asString(a, "server.nothing"));
    try std.testing.expectEqual(null, try d.asString(a, "nope"));
    try std.testing.expectError(error.TypeMismatch, d.asString(a, "server"));
    try std.testing.expectEqual(8080, try d.asInt(u16, "server.port", 1));
    try std.testing.expectEqual(1, try d.asInt(u16, "nope", 1));
    try std.testing.expectEqual(1, try d.asInt(u16, "server.nothing", 1));
    try std.testing.expectEqual(12, try d.asInt(u8, "str", 0));
    try std.testing.expectEqual(3, try d.asInt(u8, "list.2", 0));
    try std.testing.expectError(error.InvalidNumber, d.asInt(u8, "big", 0));
    try std.testing.expectError(error.InvalidNumber, d.asInt(u8, "frac", 0));
    try std.testing.expectError(error.InvalidNumber, d.asInt(u8, "server.host", 0));
    try std.testing.expectError(error.InvalidNumber, d.asInt(u8, "server.on", 0));
    try std.testing.expectEqual(0.5, try d.asFloat(f64, "server.ratio", 0));
    try std.testing.expectEqual(8080.0, try d.asFloat(f32, "server.port", 0));
    try std.testing.expectEqual(12.0, try d.asFloat(f64, "str", 0));
    try std.testing.expectEqual(2.5, try d.asFloat(f64, "nope", 2.5));
    try std.testing.expectEqual(2.5, try d.asFloat(f64, "server.nothing", 2.5));
    try std.testing.expectError(error.InvalidNumber, d.asFloat(f64, "server.host", 0));
    try std.testing.expectError(error.InvalidNumber, d.asFloat(f64, "server", 0));
    try std.testing.expect(try d.asBool("server.on", false));
    try std.testing.expect(try d.asBool("nope", true));
    try std.testing.expect(try d.asBool("server.nothing", true));
    try std.testing.expectError(error.InvalidValue, d.asBool("str", false));
    try std.testing.expectError(error.InvalidValue, d.asBool("server.port", false));
}

test "wire keeps the text as it came, config trims it" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const wire = try load(&arena, .wire);
    try std.testing.expectEqualStrings(" h ", (try wire.asString(a, "server.host")).?);
    try std.testing.expectEqualStrings("h", (try (try load(&arena, .config)).asString(a, "server.host")).?);
}

const Level = enum { info, warn };

test "enums by name" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const d = try load(&arena, .wire);
    try std.testing.expectEqual(Level.warn, (try d.asEnum(Level, a, "br.commons.level")).?);
    try std.testing.expectEqual(null, try d.asEnum(Level, a, "str"));
    try std.testing.expectEqual(null, try d.asEnum(Level, a, "nope"));
}

const Port = struct { number: u16 };
const Server = struct {
    host: []const u8,
    port: u16,
    ratio: f32 = 1,
    on: bool,
    ports: []const Port,
    nothing: ?[]const u8,
    absent: ?u8,
    level: Level = .info,
};

test "binding to structs, slices, optionals and defaults" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const d = try load(&arena, .config);
    const server = try d.asAt(Server, a, "server") orelse return error.Missing;
    try std.testing.expectEqualStrings("h", server.host);
    try std.testing.expectEqual(8080, server.port);
    try std.testing.expectEqual(0.5, server.ratio);
    try std.testing.expect(server.on);
    try std.testing.expectEqual(2, server.ports[1].number);
    try std.testing.expectEqual(null, server.nothing);
    try std.testing.expectEqual(null, server.absent);
    try std.testing.expectEqual(Level.info, server.level);
    try std.testing.expectEqual(null, try d.asAt(Server, a, "nope"));
    const numbers = try d.asAt([]const u8, a, "list.1") orelse return error.Missing;
    try std.testing.expectEqualStrings("2", numbers);
}

test "binding a whole document, lists and values" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const nums = serializer.Document.of(try json.parse(a, "[1, \"2\", 3]"), .wire);
    const list = try nums.as([]const i32, a);
    try std.testing.expectEqual(3, list.len);
    try std.testing.expectEqual(2, list[1]);

    const raw = try nums.as(serializer.Value, a);
    try std.testing.expectEqual(3, raw.list.len);
    const point = serializer.Document.of(try json.parse(a, "{\"number\": 7}"), .wire);
    try std.testing.expectEqual(7, (try point.as(Port, a)).number);
    try std.testing.expectEqual(null, try serializer.Document.of(null, .wire).as(?u8, a));
    try std.testing.expectEqual(Level.warn, try (serializer.Document.of(try json.parse(a, "\"warn\""), .wire)).as(Level, a));
}

test "binding refuses what does not fit" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const d = try load(&arena, .wire);
    try std.testing.expectError(error.MissingField, d.subtree("empty").?.as(Port, a));
    try std.testing.expectError(error.TypeMismatch, d.subtree("list").?.as(Port, a));
    try std.testing.expectError(error.TypeMismatch, d.subtree("server").?.as([]const i32, a));
    try std.testing.expectError(error.TypeMismatch, d.subtree("server").?.as([]const u8, a));
    try std.testing.expectError(error.InvalidValue, d.subtree("str").?.as(Level, a));
    try std.testing.expectError(error.InvalidNumber, d.subtree("server").?.subtree("host").?.as(u8, a));
}

test "a YAML document queries the same way" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();

    const yaml = @import("lang/yaml.zig");
    const d = serializer.Document.of(try yaml.parse(a, "server:\n  port: 9090\n  hosts: [a, b]\n"), .config);
    try std.testing.expectEqual(9090, try d.asInt(u16, "server.port", 0));
    try std.testing.expectEqualStrings("b", (try d.asString(a, "server.hosts.1")).?);
}

test "running out of memory is reported" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const d = try load(&arena, .wire);
    const failing = std.testing.failing_allocator;
    try std.testing.expectError(error.OutOfMemory, d.keys(failing));
    try std.testing.expectError(error.OutOfMemory, d.list(failing, "list"));
    try std.testing.expectError(error.OutOfMemory, d.asString(failing, "server.port"));
    try std.testing.expectError(error.OutOfMemory, d.subtree("list").?.as([]const i32, failing));
}

test "booleans, and numbers that do not fit" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const parsed = try json.parse(a, "{\"t\": true, \"f\": false, \"s\": \"False\", \"w\": 300.0, \"n\": 7, \"nan\": \"x\"}");
    const d = serializer.Document.of(parsed, .wire);
    try std.testing.expectEqualStrings("true", (try d.asString(a, "t")).?);
    try std.testing.expectEqualStrings("false", (try d.asString(a, "f")).?);
    try std.testing.expect(try d.asBool("t", false));
    try std.testing.expect(!(try d.asBool("f", true)));
    try std.testing.expect(!(try d.asBool("s", true)));
    try std.testing.expectError(error.InvalidNumber, d.asInt(u8, "t", 0));
    try std.testing.expectError(error.InvalidNumber, d.asInt(u8, "w", 0));
    try std.testing.expectEqual(300, try d.asInt(u16, "w", 0));
    try std.testing.expectEqual(7, (try d.asAt(?u8, a, "n")).?.?);
}
