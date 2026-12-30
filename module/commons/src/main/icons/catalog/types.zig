//! The types of `icons/catalog`, with what identifies the release. The functions are in `catalog.zig`; a type names the ones
//! that are its methods.
const catalogs = @import("icons/catalog/catalog.zig");

/// The release of Font Awesome Free the `.txt` files of this directory were taken from.
pub const version = "7.3.1";
/// The credit the CC BY 4.0 asks of whoever shows the icons; they are changed by `icons/outline/`.
pub const attribution = "Font Awesome Free " ++ version ++ " by Fonticons, Inc. (https://fontawesome.com), CC BY 4.0";

/// A style of Font Awesome: each has a table of icons of its own.
pub const Style = enum { solid, regular, brands };

/// `path`: the path data of the SVG, in the square `0 0 640 640`, y down.
pub const Icon = struct { name: []const u8, path: []const u8 };

/// Lines `<name> <rest>`, sorted by name; for an alias, the rest is the name of its icon.
pub const Table = struct {
    text: []const u8,

    pub const find = catalogs.findIn;
    pub const iterator = catalogs.iteratorOf;
};

/// Goes through the lines of a `Table`; `rest` is what was not read yet. The icons are slices of its text.
pub const Iterator = struct {
    rest: []const u8,

    pub const next = catalogs.next;
};
