//! The icons of Font Awesome Free (https://fontawesome.com), version `version`: every icon of its styles solid, regular
//! and brands, as the path data of the SVGs of `svgs-full` of its npm package (each in the square `0 0 640 640`), written
//! to `icons/<style>.txt` by `build/fontawesome/update.zig`, with its aliases (`home` is `house`) in `icons/aliases.txt`.
//! The license is `icons/LICENSE.txt`: the icons are CC BY 4.0, and whoever shows them gives `attribution`.
//! `icons/outline.zig` turns the path data into the quadratic contours of a glyph.
const std = @import("std");

/// The release of Font Awesome Free the files of `icons/` were taken from.
pub const version = "7.3.1";
/// The credit the CC BY 4.0 asks of whoever shows the icons; they are changed by `icons/outline.zig`.
pub const attribution = "Font Awesome Free " ++ version ++ " by Fonticons, Inc. (https://fontawesome.com), CC BY 4.0";

/// A style of Font Awesome: each has a table of icons of its own.
pub const Style = enum { solid, regular, brands };

/// `path`: the path data of the SVG, in the square `0 0 640 640`, y down.
pub const Icon = struct { name: []const u8, path: []const u8 };

/// The icons of each style, embedded in the binary.
const tables = std.enums.EnumArray(Style, Table).init(.{
    .solid = .{ .text = @embedFile("icons/solid.txt") },
    .regular = .{ .text = @embedFile("icons/regular.txt") },
    .brands = .{ .text = @embedFile("icons/brands.txt") },
});
/// The other names of the icons, the same for every style.
const aliases: Table = .{ .text = @embedFile("icons/aliases.txt") };

/// The icon `name` of `style`, by its name or an alias of it.
pub fn find(style: Style, name: []const u8) ?Icon {
    const table = tables.get(style);
    if (table.find(name)) |icon| return icon;
    const alias = aliases.find(name) orelse return null;
    return table.find(alias.path);
}

/// How many icons `style` has, aliases aside.
pub fn count(style: Style) usize {
    return std.mem.count(u8, tables.get(style).text, "\n");
}

/// Every icon of `style`, by name.
pub fn iterator(style: Style) Iterator {
    return tables.get(style).iterator();
}

/// Lines `<name> <rest>`, sorted by name; for an alias, the rest is the name of its icon.
pub const Table = struct {
    text: []const u8,

    /// Binary search of the lines: from the middle byte it goes back to the start of its line.
    pub fn find(self: Table, name: []const u8) ?Icon {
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

    pub fn iterator(self: Table) Iterator {
        return .{ .rest = self.text };
    }
};

/// Goes through the lines of a `Table`; `rest` is what was not read yet. The icons are slices of its text.
pub const Iterator = struct {
    rest: []const u8,

    pub fn next(self: *Iterator) ?Icon {
        if (self.rest.len == 0) return null;
        const end = std.mem.indexOfScalar(u8, self.rest, '\n') orelse self.rest.len;
        const line = self.rest[0..end];
        self.rest = self.rest[@min(end + 1, self.rest.len)..];
        return entry(line);
    }
};

fn entry(line: []const u8) Icon {
    const space = std.mem.indexOfScalar(u8, line, ' ') orelse line.len;
    return .{ .name = line[0..space], .path = line[@min(space + 1, line.len)..] };
}
