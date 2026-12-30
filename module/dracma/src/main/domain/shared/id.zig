//! Identifiers of 16 bytes (version 4); the text of 36 characters is only for messages and logs.
const std = @import("std");

/// The bytes in the order the text writes them; compared with `eql`.
pub const Id = [16]u8;

pub fn eql(a: Id, b: Id) bool {
    return std.mem.eql(u8, &a, &b);
}

pub fn random(io: std.Io) Id {
    return generate(io);
}

fn generate(io: std.Io) Id {
    var id: Id = undefined;
    io.random(&id);
    id[6] = (id[6] & 0x0f) | 0x40;
    id[8] = (id[8] & 0x3f) | 0x80;
    return id;
}

pub fn text(id: Id, out: *[36]u8) []const u8 {
    const hex = std.fmt.bytesToHex(id, .lower);
    var at: usize = 0;
    for (out, 0..) |*byte, i| {
        const dash = i == 8 or i == 13 or i == 18 or i == 23;
        byte.* = if (dash) '-' else hex[at];
        at += @intFromBool(!dash);
    }
    return out;
}

/// The id a text of 36 characters writes; anything else is not one.
pub fn parse(source: []const u8) ?Id {
    if (source.len != 36) return null;
    if (source[8] != '-' or source[13] != '-' or source[18] != '-' or source[23] != '-') return null;
    var hex: [32]u8 = undefined;
    @memcpy(hex[0..8], source[0..8]);
    @memcpy(hex[8..12], source[9..13]);
    @memcpy(hex[12..16], source[14..18]);
    @memcpy(hex[16..20], source[19..23]);
    @memcpy(hex[20..32], source[24..36]);
    var id: Id = undefined;
    _ = std.fmt.hexToBytes(&id, &hex) catch return null;
    return id;
}

/// Where the ids a use case makes come from; `sequence` repeats them, for tests and replays.
pub const Source = union(enum) {
    random: std.Io,
    sequence: *u32,

    pub fn next(self: Source) Id {
        switch (self) {
            .random => |io| return generate(io),
            .sequence => |counter| {
                counter.* += 1;
                var id: Id = @splat(0xEE);
                std.mem.writeInt(u32, id[12..16], counter.*, .big);
                return id;
            },
        }
    }
};
