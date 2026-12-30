//! A font of a page: what each code shows and how wide it is.
const std = @import("std");
const Allocator = std.mem.Allocator;

const cmap = @import("pdf/cmap.zig");
const encoding = @import("pdf/encoding.zig");
const files = @import("pdf/file.zig");
const Error = files.Error;
const File = files.File;
const objects = @import("pdf/object.zig");
const Dict = objects.Dict;
const widths = @import("pdf/widths.zig");

/// A font as `load` leaves it: `unicode`, its `/ToUnicode`, comes before `codes`.
pub const Font = struct {
    /// Composite fonts have codes of two bytes.
    wide: bool = false,
    unicode: cmap.Map = .empty,
    /// Of the simple fonts without a map.
    codes: [256]u21,
    widths: widths.Widths = .{},

    pub fn size(self: *const Font) usize {
        return if (self.wide) 2 else 1;
    }

    /// The text of the code, in UTF-8; empty when the font doesn't say.
    pub fn text(self: *const Font, a: Allocator, code: u32) Allocator.Error![]const u8 {
        if (self.unicode.get(code)) |found| return found;
        if (self.wide or code > 255) return "";
        var buffer: [4]u8 = undefined;
        const length = std.unicode.utf8Encode(self.codes[code], &buffer) catch return "";
        return a.dupe(u8, buffer[0..length]);
    }

    /// In units of the text space, for a size of one.
    pub fn width(self: *const Font, code: u32) f64 {
        return self.widths.of(code);
    }

    /// That of the space, which parts words; a quarter of the size when the font has none.
    pub fn space(self: *const Font) f64 {
        const found = self.width(32);
        return if (!self.wide and found > 0) found else 0.25;
    }
};

pub fn load(file: *File, dict: Dict) Error!Font {
    var font: Font = .{ .codes = undefined };
    for (&font.codes, 0..) |*code, i| code.* = encoding.winAnsi(@intCast(i));
    try file.budget.spend(dict.entries.len);
    const subtype = dict.get("Subtype").asName();
    font.wide = std.mem.eql(u8, subtype, "Type0");
    const map = try file.resolve(dict.get("ToUnicode"));
    if (map == .stream) font.unicode = try cmap.parse(file.budget, try file.content(map));
    if (font.wide) {
        font.widths = try widths.composite(file, dict);
    } else {
        try differences(file, dict, &font.codes);
        font.widths = try widths.simple(file, dict, &font.codes);
    }
    return font;
}

/// `/Differences [code /name /name code /name]` over the base encoding.
fn differences(file: *File, dict: Dict, codes: *[256]u21) Error!void {
    const found = (try file.get(dict, "Encoding")).asDict();
    var code: usize = 0;
    const listed = (try file.get(found, "Differences")).asArray();
    try file.budget.spend(listed.len);
    for (listed) |item| {
        if (item == .number) {
            code = item.asIndex();
            continue;
        }
        if (code > 255) continue;
        if (encoding.named(item.asName())) |character| codes[code] = character;
        code += 1;
    }
}
