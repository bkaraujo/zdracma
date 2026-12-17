//! The fixed-point arithmetic of the interpreter, rounded as FreeType rounds it, so that hinted points land where
//! FreeType puts them: 26.6 coordinates, 16.16 scales and 2.14 unit vectors.
const std = @import("std");

/// `a · b / 65536`, rounded half away from zero.
pub fn mulFix(a: i32, b: i32) i32 {
    const ab = @as(i64, a) * b;
    return @truncate((ab + 0x8000 - @intFromBool(ab < 0)) >> 16);
}

/// `a · b / c`, rounded half away from zero; `c` 0 gives the largest value.
pub fn mulDiv(a: i32, b: i32, c: i32) i32 {
    return quotient(a, b, c, true);
}

/// `a · b / c`, truncated; `c` 0 gives the largest value.
pub fn mulDivNoRound(a: i32, b: i32, c: i32) i32 {
    return quotient(a, b, c, false);
}

fn quotient(a: i32, b: i32, c: i32, rounded: bool) i32 {
    const divisor: u64 = @abs(c);
    const half: u64 = if (rounded) divisor / 2 else 0;
    const magnitude: u64 = if (divisor == 0) 0x7FFFFFFF else (@as(u64, @abs(a)) * @abs(b) + half) / divisor;
    return signed(magnitude, @intFromBool(a < 0) ^ @intFromBool(b < 0) ^ @intFromBool(c < 0));
}

/// The magnitude with the sign, `negative` 1, cut to 32 bits.
fn signed(magnitude: u64, negative: u1) i32 {
    const value: i64 = @intCast(magnitude);
    return @truncate(if (negative == 1) -value else value);
}

/// `a · 65536 / b`, rounded; `b` 0 gives the largest value.
pub fn divFix(a: i32, b: i32) i32 {
    const divisor: u64 = @abs(b);
    const magnitude: u64 = if (divisor == 0) 0x7FFFFFFF else ((@as(u64, @abs(a)) << 16) + divisor / 2) / divisor;
    return signed(magnitude, @intFromBool(a < 0) ^ @intFromBool(b < 0));
}

/// `a · b / 16384`, `b` a 2.14 number.
pub fn mulFix14(a: i32, b: i32) i32 {
    const ab = @as(i64, a) * b;
    return @truncate((ab + 0x2000 + (ab >> 63)) >> 14);
}

/// The dot product of `a` and the 2.14 vector `b`.
pub fn dotFix14(a: [2]i32, b: [2]i32) i32 {
    const sum = @as(i64, a[0]) * b[0] + @as(i64, a[1]) * b[1];
    return @truncate((sum + 0x2000 + (sum >> 63)) >> 14);
}

/// To the nearest pixel, half up.
pub fn round(value: i32) i32 {
    return (value +% 32) & -64;
}

pub fn floor(value: i32) i32 {
    return value & -64;
}

pub fn ceiling(value: i32) i32 {
    return (value +% 63) & -64;
}

/// The unit vector of `x, y` in 2.14, as FreeType's `FT_Vector_NormLen` finds it; `0, 0` has none.
pub fn normalize(x: i32, y: i32) ?[2]i32 {
    if (x == 0 and y == 0) return null;
    return unit(x, y);
}

/// The same for `x, y` not both 0.
pub fn unit(x: i32, y: i32) [2]i32 {
    var vector = normLen(@abs(x), @abs(y));
    if (x < 0) vector[0] = -vector[0];
    if (y < 0) vector[1] = -vector[1];
    return .{ @divTrunc(vector[0], 4), @divTrunc(vector[1], 4) };
}

/// The 16.16 unit vector of two magnitudes, not both 0: scaled so that their length is near 1, then corrected by
/// Newton's iteration.
fn normLen(ax: u32, ay: u32) [2]i32 {
    if (ax == 0) return .{ 0, 0x10000 };
    if (ay == 0) return .{ 0x10000, 0 };
    var x = ax;
    var y = ay;
    const first = estimate(x, y);
    const msb: i32 = 31 - @as(i32, @clz(first));
    var shift: i32 = 31 - msb;
    shift -= 15 + @as(i32, @intFromBool(first >= (@as(u32, 0xAAAAAAAA) >> @intCast(shift))));
    var length = first;
    if (shift > 0) {
        x <<= @intCast(shift);
        y <<= @intCast(shift);
        length = estimate(x, y);
    } else {
        x >>= @intCast(-shift);
        y >>= @intCast(-shift);
        length >>= @intCast(-shift);
    }
    return newton(@bitCast(x), @bitCast(y), 0x10000 - @as(i32, @bitCast(length)));
}

/// The larger plus half the smaller: within 12 % of the length.
fn estimate(x: u32, y: u32) u32 {
    return if (x > y) x + (y >> 1) else y + (x >> 1);
}

fn newton(x: i32, y: i32, start: i32) [2]i32 {
    var b = start;
    while (true) {
        const u: u32 = @bitCast(x +% ((x *% b) >> 16));
        const v: u32 = @bitCast(y +% ((y *% b) >> 16));
        var z: i32 = @divTrunc(-%@as(i32, @bitCast(u *% u +% v *% v)), 0x200);
        z = @divTrunc(z *% ((0x10000 +% b) >> 8), 0x10000);
        b +%= z;
        if (z <= 0) return .{ @bitCast(u), @bitCast(v) };
    }
}
