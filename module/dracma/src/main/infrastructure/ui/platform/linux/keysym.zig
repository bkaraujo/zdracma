//! The X keysyms (what libxkbcommon gives for a key, in the layout and with the modifiers) as the keys of
//! `platform/event.zig`: the ones the app tells apart by a table, a character by its code point.
const events = @import("infrastructure/ui/platform/event.zig");

/// A key and, for `character`, its code point.
pub const Which = struct { key: events.Key, codepoint: u21 = 0 };

/// The keysyms with a `Key` of their own; two of them may give the same one, as the left and the right Shift.
const table = [_]struct { u32, events.Key }{
    .{ 0xff08, .backspace },
    .{ 0xff09, .tab },
    // Shift and Tab.
    .{ 0xfe20, .tab },
    .{ 0xff0d, .enter },
    .{ 0xff8d, .enter },
    .{ 0xff1b, .escape },
    .{ 0xffff, .delete },
    .{ 0xff9f, .delete },
    .{ 0xff63, .insert },
    .{ 0xff9e, .insert },
    .{ 0xff50, .home },
    .{ 0xff95, .home },
    .{ 0xff57, .end },
    .{ 0xff9c, .end },
    .{ 0xff55, .page_up },
    .{ 0xff9a, .page_up },
    .{ 0xff56, .page_down },
    .{ 0xff9b, .page_down },
    .{ 0xff51, .left },
    .{ 0xff96, .left },
    .{ 0xff53, .right },
    .{ 0xff98, .right },
    .{ 0xff52, .up },
    .{ 0xff97, .up },
    .{ 0xff54, .down },
    .{ 0xff99, .down },
    .{ 0xffbe, .f1 },
    .{ 0xffbf, .f2 },
    .{ 0xffc0, .f3 },
    .{ 0xffc1, .f4 },
    .{ 0xffc2, .f5 },
    .{ 0xffc3, .f6 },
    .{ 0xffc4, .f7 },
    .{ 0xffc5, .f8 },
    .{ 0xffc6, .f9 },
    .{ 0xffc7, .f10 },
    .{ 0xffc8, .f11 },
    .{ 0xffc9, .f12 },
    .{ 0xffe1, .shift },
    .{ 0xffe2, .shift },
    .{ 0xffe3, .control },
    .{ 0xffe4, .control },
    .{ 0xffe9, .alt },
    .{ 0xffea, .alt },
    // AltGr.
    .{ 0xfe03, .alt },
    .{ 0xffeb, .super },
    .{ 0xffec, .super },
    .{ 0xffe5, .caps_lock },
    .{ 0xff67, .menu },
};

pub fn which(sym: u32) Which {
    for (table) |entry| {
        if (entry[0] == sym) return .{ .key = entry[1] };
    }
    if (codepoint(sym)) |character| return .{ .key = .character, .codepoint = character };
    return .{ .key = .other };
}

/// Latin-1 keysyms are their code point; the others of Unicode are it plus 0x01000000.
fn codepoint(sym: u32) ?u21 {
    if (sym >= 0x20 and sym <= 0x7e) return @intCast(sym);
    if (sym >= 0xa0 and sym <= 0xff) return @intCast(sym);
    if (sym >= 0x01000100 and sym <= 0x0110ffff) return @intCast(sym - 0x01000000);
    return null;
}
