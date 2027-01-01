//! The functions of `platform/xkb/keymap`.
const events = @import("infrastructure/ui/platform/event.zig");
const keymap_types = @import("infrastructure/ui/platform/xkb/keymap/types.zig");
const Real = keymap_types.Real;

pub fn bit(real: Real) u32 {
    return @as(u32, 1) << @backingInt(real);
}

/// Control with an ASCII character: libxkbcommon's `XkbToControl` (`a` is 0x01, `2` is NUL, `8` is DEL).
pub fn control(text: *events.Text) void {
    if (text.len != 1) return;
    const c = text.bytes[0];
    text.bytes[0] = switch (c) {
        '@'...'~', ' ' => c & 0x1f,
        '2' => 0,
        '3'...'7' => c - ('3' - 0x1b),
        '8' => 0x7f,
        '/' => '_' & 0x1f,
        else => c,
    };
    // NUL types nothing.
    if (text.bytes[0] == 0) text.len = 0;
}
