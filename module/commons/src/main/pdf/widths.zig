//! How wide each code of a font is.
const std = @import("std");

const files = @import("pdf/file.zig");
const Error = files.Error;
const File = files.File;
const objects = @import("pdf/object.zig");
const Dict = objects.Dict;
const Value = objects.Value;

/// In units of the text space, for a size of one; `other` is that of the codes not in `by_code`.
pub const Widths = struct {
    by_code: std.array_hash_map.Auto(u32, f64) = .empty,
    other: f64 = 0.5,

    pub fn of(self: *const Widths, code: u32) f64 {
        return self.by_code.get(code) orelse self.other;
    }
};

/// `/FirstChar` and `/Widths`; without them, the measures of the standard fonts.
pub fn simple(file: *File, dict: Dict, codes: *const [256]u21) Error!Widths {
    var result: Widths = .{};
    const listed = (try file.get(dict, "Widths")).asArray();
    if (listed.len == 0) return standard(file, dict.get("BaseFont").asName(), codes);
    // A Type3 font measures in its own space.
    const matrix = (try file.get(dict, "FontMatrix")).asArray();
    const unit = if (matrix.len > 0) matrix[0].asNumber() else 0.001;
    const first = dict.get("FirstChar").asIndex();
    try file.budget.spend(listed.len);
    for (listed, first..) |width, code| {
        try result.by_code.put(file.a, @truncate(code), (try file.resolve(width)).asNumber() * unit);
    }
    return result;
}

/// Courier is fixed; Helvetica has its table; the rest is half the size.
fn standard(file: *File, name: []const u8, codes: *const [256]u21) Error!Widths {
    var result: Widths = .{};
    if (std.mem.find(u8, name, "Courier") != null) result.other = 0.6;
    if (std.mem.find(u8, name, "Helvetica") == null and std.mem.find(u8, name, "Arial") == null) return result;

    const helvetica = @import("pdf/helvetica.zig");
    const table = if (std.mem.find(u8, name, "Bold") != null) &helvetica.bold else &helvetica.regular;
    for (codes, 0..) |character, code| {
        const measured = latin(character) orelse continue;
        try result.by_code.put(file.a, @intCast(code), @as(f64, @floatFromInt(table[measured])) * 0.001);
    }
    return result;
}

/// Where the character is in the tables, which go by WinAnsi from 32.
fn latin(character: u21) ?usize {
    if (character >= 32 and character < 127) return character - 32;
    return if (character >= 160 and character < 256) character - 32 else null;
}

/// `/DW` and `/W` of the descendant font.
pub fn composite(file: *File, dict: Dict) Error!Widths {
    const listed = (try file.get(dict, "DescendantFonts")).asArray();
    if (listed.len == 0) return .{};
    const font = (try file.resolve(listed[0])).asDict();
    var result: Widths = .{ .other = 1 };
    const default = try file.get(font, "DW");
    if (default != .null) result.other = default.asNumber() * 0.001;
    try ranges(file, &result, (try file.get(font, "W")).asArray());
    return result;
}

/// `first [w w w]` or `first last w`.
fn ranges(file: *File, into: *Widths, listed: []const Value) Error!void {
    var i: usize = 0;
    while (i + 1 < listed.len) {
        const first = listed[i].asIndex();
        const next = try file.resolve(listed[i + 1]);
        if (next == .array) {
            try file.budget.spend(next.array.len);
            for (next.array, first..) |width, code| try into.by_code.put(file.a, @truncate(code), width.asNumber() * 0.001);
            i += 2;
            continue;
        }
        if (i + 2 >= listed.len) return;
        try range(file, into, .{ first, next.asIndex() }, listed[i + 2].asNumber() * 0.001);
        i += 3;
    }
}

fn range(file: *File, into: *Widths, bounds: [2]usize, width: f64) Error!void {
    if (bounds[1] < bounds[0] or bounds[1] > 0xFFFF) return;
    // The same codes may come in many ranges.
    try file.budget.spend(bounds[1] - bounds[0] + 1);
    for (bounds[0]..bounds[1] + 1) |code| try into.by_code.put(file.a, @intCast(code), width);
}
