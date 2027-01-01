//! The methods of `Note`.
const types = @import("infrastructure/ui/widgets/toast/types.zig");
const Note = types.Note;

/// What to show: nothing once the person changed something after the line first showed (`docs/LEIAUTE.md` §2.1).
pub fn shown(self: *Note, edits: u32) []const u8 {
    const first = self.seen orelse edits;
    self.seen = first;
    if (first != edits) self.len = 0;
    return self.text();
}

pub fn set(self: *Note, line: []const u8) void {
    self.seen = null;

    const toast = @import("infrastructure/ui/widgets/toast/toast.zig");
    const kept = toast.cut(line, self.buffer.len);
    @memcpy(self.buffer[0..kept.len], kept);
    self.len = @intCast(kept.len);
}

pub fn text(self: *const Note) []const u8 {
    return self.buffer[0..self.len];
}
