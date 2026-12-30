//! The arithmetic of the transformations of a page.
const Matrix = @import("pdf/content/types.zig").Matrix;
const Value = @import("pdf/object/types.zig").Value;

pub fn translation(x: f64, y: f64) Matrix {
    return .{ .values = .{ 1, 0, 0, 1, x, y } };
}

/// The identity when it is not six numbers.
pub fn of(array: []const Value) Matrix {
    var result: Matrix = .{};
    if (array.len != 6) return result;
    for (&result.values, array) |*value, item| value.* = item.asNumber();
    return result;
}

/// This one and then `other`.
pub fn times(self: Matrix, other: Matrix) Matrix {
    const m = self.values;
    const n = other.values;
    return .{ .values = .{
        m[0] * n[0] + m[1] * n[2],
        m[0] * n[1] + m[1] * n[3],
        m[2] * n[0] + m[3] * n[2],
        m[2] * n[1] + m[3] * n[3],
        m[4] * n[0] + m[5] * n[2] + n[4],
        m[4] * n[1] + m[5] * n[3] + n[5],
    } };
}
