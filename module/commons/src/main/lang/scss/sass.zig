//! The indented syntax of Sass (`.sass`), as an adapter: the same sheet with the braces and semicolons of SCSS, line by
//! line, so an error keeps its place. `=name` is `@mixin name`, and `+name`, `@include name`. A selector may go on in
//! the next line after a comma; a comment takes the lines indented under it.
const std = @import("std");
const Allocator = std.mem.Allocator;

const Error = @import("lang/scss/types.zig").Error;

/// `source` in SCSS; on an error, `line` is where.
pub fn braced(a: Allocator, source: []const u8, line: *usize) Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var levels: std.ArrayList(usize) = .empty;
    try levels.append(a, 0);
    // The end of the last statement in `out`: what comes next says whether it opens a block.
    var last: ?usize = null;
    // The indentation of the comment being skipped.
    var comment: ?usize = null;
    var goes_on = false;
    var lines = std.mem.splitScalar(u8, source, '\n');
    line.* = 0;

    const texts = @import("lang/scss/text.zig");
    while (lines.next()) |raw| {
        line.* += 1;
        if (line.* > 1) try out.append(a, '\n');
        const text = std.mem.trim(u8, raw, " \t\r");
        if (text.len == 0) continue;
        const indent = raw.len - std.mem.trimStart(u8, raw, " \t").len;
        comment = commented(text, indent, comment);
        if (comment != null) continue;
        const said = texts.trimmed(try texts.uncommented(a, text));
        if (!goes_on) try settle(a, &out, &levels, last, indent);
        goes_on = said[said.len - 1] == ',';
        const long = if (said[0] == '=') "@mixin " else if (said[0] == '+' and said.len > 1 and texts.isName(said[1])) "@include " else "";
        try out.appendSlice(a, long);
        try out.appendSlice(a, said[@intFromBool(long.len > 0)..]);
        last = out.items.len;
    }
    if (goes_on) return error.Syntax;
    try settle(a, &out, &levels, last, 0);
    return out.items;
}

/// The indentation of the comment the line is in: the one before, `under`, which has all that is indented more, or its
/// own; null when it is in none.
fn commented(text: []const u8, indent: usize, under: ?usize) ?usize {
    if (under) |kept| if (indent > kept) return kept;
    return if (std.mem.startsWith(u8, text, "//") or std.mem.startsWith(u8, text, "/*")) indent else null;
}

/// Ends the statement at `last`, now that the next is known to be at `indent`: it opens a block, or ends, closing those
/// the next is out of.
fn settle(a: Allocator, out: *std.ArrayList(u8), levels: *std.ArrayList(usize), last: ?usize, indent: usize) Error!void {
    const place = last orelse return if (indent > 0) error.Syntax else {};
    if (indent > levels.items[levels.items.len - 1]) {
        try levels.append(a, indent);
        return out.insertSlice(a, place, " {");
    }
    var end: std.ArrayList(u8) = .empty;
    try end.append(a, ';');
    while (levels.items[levels.items.len - 1] > indent) {
        _ = levels.pop();
        try end.append(a, '}');
    }
    if (levels.items[levels.items.len - 1] != indent) return error.Syntax;
    try out.insertSlice(a, place, end.items);
}
