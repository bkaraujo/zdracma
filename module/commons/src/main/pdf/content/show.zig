//! Showing a string: a glyph for each code.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("pdf/content/types.zig");
const Glyph = types.Glyph;
const State = types.State;

pub fn string(a: Allocator, state: *State, out: *std.ArrayList(Glyph), bytes: []const u8) (error{Unreadable} || Allocator.Error)!void {
    const font = state.font orelse return error.Unreadable;
    const size = font.size();
    var at: usize = 0;
    while (at + size <= bytes.len) : (at += size) {
        var code: u32 = 0;
        for (bytes[at..][0..size]) |byte| code = code * 256 + byte;
        const width = font.width(code) * state.size;
        const glyph = placed(state, width, font.space() * state.size, try font.text(a, code));
        // A place that is not a number breaks the order the lines are sorted by.
        for ([_]f64{ glyph.x, glyph.y, glyph.end, glyph.space, glyph.height }) |value| {
            if (!std.math.isFinite(value)) return error.Unreadable;
        }
        try out.append(a, glyph);
        const extra: f64 = if (size == 1 and code == 32) state.word_spacing else 0;
        state.advance(width + state.char_spacing + extra);
    }
}

fn placed(state: *const State, width: f64, space: f64, text: []const u8) Glyph {
    const to_page = types.Matrix.translation(0, state.rise).times(state.text).times(state.ctm);
    const horizontal = @abs(to_page.values[0]);
    return .{
        .x = to_page.values[4],
        .y = to_page.values[5],
        .end = to_page.values[4] + width * state.scale * horizontal,
        .space = space * state.scale * horizontal,
        .height = state.size * @abs(to_page.values[3]),
        .text = text,
    };
}
