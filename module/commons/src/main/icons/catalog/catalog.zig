//! Every icon of the styles solid, regular and brands, as the path data of the SVGs of `svgs-full` of the npm package (each in
//! the square `0 0 640 640`), written to `<style>.txt` by `build/fontawesome/update.zig`, with its aliases (`home` is
//! `house`) in `aliases.txt`.
const std = @import("std");

const types = @import("icons/catalog/types.zig");

/// The icons of each style, embedded in the binary.
const tables = std.enums.EnumArray(types.Style, types.Table).init(.{
    .solid = .{ .text = @embedFile("solid.txt") },
    .regular = .{ .text = @embedFile("regular.txt") },
    .brands = .{ .text = @embedFile("brands.txt") },
});
/// The other names of the icons, the same for every style.
const aliases: types.Table = .{ .text = @embedFile("aliases.txt") };

/// The icon `name` of `style`, by its name or an alias of it.
pub fn find(style: types.Style, name: []const u8) ?types.Icon {
    const table = tables.get(style);
    if (table.find(name)) |icon| return icon;
    const alias = aliases.find(name) orelse return null;
    return table.find(alias.path);
}

/// How many icons `style` has, aliases aside.
pub fn count(style: types.Style) usize {
    return std.mem.count(u8, tables.get(style).text, "\n");
}

/// Every icon of `style`, by name.
pub fn iterator(style: types.Style) types.Iterator {
    return tables.get(style).iterator();
}

/// Binary search of the lines: from the middle byte it goes back to the start of its line.
pub fn findIn(self: types.Table, name: []const u8) ?types.Icon {
    var low: usize = 0;
    var high = self.text.len;
    while (low < high) {
        var start = low + (high - low) / 2;
        while (start > low and self.text[start - 1] != '\n') start -= 1;
        const end = std.mem.indexOfScalarPos(u8, self.text, start, '\n') orelse self.text.len;
        const icon = entry(self.text[start..end]);
        switch (std.mem.order(u8, name, icon.name)) {
            .eq => return icon,
            .lt => high = start,
            .gt => low = end + 1,
        }
    }
    return null;
}

pub fn iteratorOf(self: types.Table) types.Iterator {
    return .{ .rest = self.text };
}

pub fn next(self: *types.Iterator) ?types.Icon {
    if (self.rest.len == 0) return null;
    const end = std.mem.indexOfScalar(u8, self.rest, '\n') orelse self.rest.len;
    const line = self.rest[0..end];
    self.rest = self.rest[@min(end + 1, self.rest.len)..];
    return entry(line);
}

fn entry(line: []const u8) types.Icon {
    const space = std.mem.indexOfScalar(u8, line, ' ') orelse line.len;
    return .{ .name = line[0..space], .path = line[@min(space + 1, line.len)..] };
}
