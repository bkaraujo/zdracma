//! Imported, as `coverage_probe`, by the sources that `coverage_instrument.zig` rewrites: each branch taken is written
//! once, as a line with its id, to the file named by `DRACMA_COVERAGE`; a decision whose condition is known at
//! compile time is written as `x<id>`, and the coverage check leaves it out. Nothing is written at compile time.
const std = @import("std");

/// More than the branches of the application; the instrumenter refuses to number past it.
pub const capacity = 1 << 16;

/// The branches already written, by id, so that each is written once.
var written: [capacity]bool = @splat(false);
/// The decisions already written as known at compile time, by id.
var exclusions: [capacity]bool = @splat(false);
/// The file of `DRACMA_COVERAGE`, opened by the first line written and never closed; null until then.
var file: ?std.c.fd_t = null;

/// `value` unchanged, after writing which way the decision `id` went: `id` when true, not null or not an error,
/// `id + 1` otherwise.
pub inline fn cond(id: u32, value: anytype) @TypeOf(value) {
    if (!@inComptime()) {
        if (known(value)) exclude(id) else write(if (taken(value)) id else id + 1);
    }
    return value;
}

/// `cond` for a condition captured by pointer (`|*x|`): `pointer` unchanged, the decision taken from `pointer.*`.
pub inline fn ref(id: u32, pointer: anytype) @TypeOf(pointer) {
    _ = cond(id, pointer.*);
    return pointer;
}

/// `value` unchanged: the operand of the `switch` `id`, whose prongs are left out when it is known at compile time.
pub inline fn operand(id: u32, value: anytype) @TypeOf(value) {
    if (!@inComptime() and known(value)) exclude(id);
    return value;
}

/// `ref` for a `switch` whose prongs capture by pointer.
pub inline fn operandRef(id: u32, pointer: anytype) @TypeOf(pointer) {
    _ = operand(id, pointer.*);
    return pointer;
}

/// Writes the prong `id` and is `true` known at compile time, so `if (hit(id)) (x) else unreachable` is `x`.
pub inline fn hit(id: u32) bool {
    if (!@inComptime()) write(id);
    return true;
}

/// Whether `value` is known at compile time: the field of a tuple made from it is then `comptime`.
inline fn known(value: anytype) bool {
    return @typeInfo(@TypeOf(.{value})).@"struct".field_attrs[0].@"comptime";
}

inline fn taken(value: anytype) bool {
    return switch (@typeInfo(@TypeOf(value))) {
        .bool => value,
        .optional => value != null,
        .error_union => if (value) |_| true else |_| false,
        else => @compileError("coverage: a condition must be a bool, an optional or an error union"),
    };
}

fn write(id: u32) void {
    if (written[id]) return;
    written[id] = true;
    line("", id);
}

fn exclude(id: u32) void {
    if (exclusions[id]) return;
    exclusions[id] = true;
    line("x", id);
}

/// Appends `<prefix><id>\n` to the file; without `DRACMA_COVERAGE` (a test run out of the check) nothing.
fn line(prefix: []const u8, id: u32) void {
    const fd = file orelse open() orelse return;
    var buffer: [16]u8 = undefined;
    const text = std.fmt.bufPrint(&buffer, "{s}{d}\n", .{ prefix, id }) catch return;
    _ = std.c.write(fd, text.ptr, text.len);
}

fn open() ?std.c.fd_t {
    const path = std.c.getenv("DRACMA_COVERAGE") orelse return null;
    const fd = std.c.open(path, .{ .ACCMODE = .WRONLY, .CREAT = true, .APPEND = true }, @as(c_uint, 0o644));
    if (fd < 0) return null;
    file = fd;
    return fd;
}

test "keeps the value and the type known at compile time" {
    comptime std.debug.assert(cond(0, true));
    comptime std.debug.assert(hit(1));
    const maybe: ?u8 = 3;
    try std.testing.expectEqual(3, cond(2, maybe).?);
    const failed: anyerror!u8 = error.Failed;
    try std.testing.expectError(error.Failed, cond(4, failed));
    var slot: ?u8 = 1;
    if (ref(6, &slot).*) |*value| value.* += 1;
    try std.testing.expectEqual(2, slot);
}
