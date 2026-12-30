//! The text of a PDF, page by page, in lines of cells: what a table shows, each value with where it stands.
const std = @import("std");
const Allocator = std.mem.Allocator;

const budgets = @import("pdf/budget.zig");
pub const Limits = budgets.Limits;
const cells = @import("pdf/cells.zig");
const files = @import("pdf/file.zig");
pub const Error = files.Error;
const File = files.File;
const objects = @import("pdf/object.zig");
const Dict = objects.Dict;
const Value = objects.Value;
const show = @import("pdf/show.zig");

/// The most pages read: a document with more is `error.Unreadable`.
const pages_max = 500;

/// Walks the tree of pages, in order, adding the lines of each to `lines`.
const Reader = struct {
    file: File,
    lines: std.ArrayList(cells.Line) = .empty,
    /// Of the page being read.
    glyphs: std.ArrayList(show.Glyph) = .empty,
    pages: usize = 0,

    /// What a page doesn't say comes from its parents.
    fn node(self: *Reader, value: Value, inherited: Inherited, depth: u8) Error!void {
        const dict = (try self.file.resolve(value)).asDict();
        var own = inherited;
        const resources = try self.file.get(dict, "Resources");
        if (resources != .null) own.resources = resources.asDict();
        const box = (try self.file.get(dict, "MediaBox")).asArray();
        if (box.len == 4) own.left = box[0].asNumber();
        const kids = (try self.file.get(dict, "Kids")).asArray();
        if (kids.len == 0) return self.page(dict, own);
        if (depth >= 32) return error.Unreadable;
        for (kids) |kid| try self.node(kid, own, depth + 1);
    }

    fn page(self: *Reader, dict: Dict, inherited: Inherited) Error!void {
        self.pages += 1;
        if (self.pages > pages_max) return error.Unreadable;
        self.glyphs.clearRetainingCapacity();

        const content = @import("pdf/content.zig");
        var interpreter: content.Interpreter = .{ .file = &self.file, .resources = inherited.resources, .out = &self.glyphs };

        const matrices = @import("pdf/matrix.zig");
        interpreter.state.ctm = matrices.Matrix.translation(-inherited.left, 0);
        try interpreter.run(try self.contents(dict));

        const words = @import("pdf/words.zig");
        try words.lines(self.file.a, self.glyphs.items, &self.lines);
    }

    /// One stream or many, as one.
    fn contents(self: *Reader, dict: Dict) Error![]const u8 {
        const found = try self.file.get(dict, "Contents");
        if (found == .null) return "";
        if (found != .array) return self.file.content(found);
        var result: std.ArrayList(u8) = .empty;
        for (found.array) |part| {
            try result.appendSlice(self.file.a, try self.file.content(part));
            try result.append(self.file.a, '\n');
        }
        return result.items;
    }
};

/// What a page takes from its parents: the resources, and the left edge of its box, in points.
const Inherited = struct { resources: Dict = .{}, left: f64 = 0 };

/// The lines of every page, in order. `a` is an arena. An empty `password` opens what only forbids.
pub fn read(a: Allocator, bytes: []const u8, password: []const u8) Error![]const cells.Line {
    return readWithin(a, bytes, password, .{});
}

/// `read`, refusing the document that would spend more than `limits`.
pub fn readWithin(a: Allocator, bytes: []const u8, password: []const u8, limits: Limits) Error![]const cells.Line {
    var budget: budgets.Budget = .init(a, limits);
    return pagesOf(&budget, bytes, password) catch |err| {
        return if (err == error.OutOfMemory and budget.exhausted) error.Unreadable else err;
    };
}

fn pagesOf(budget: *budgets.Budget, bytes: []const u8, password: []const u8) Error![]const cells.Line {
    var reader: Reader = .{ .file = try .open(budget, bytes, password) };
    const root = (try reader.file.get(reader.file.table.trailer, "Root")).asDict();
    const pages = root.get("Pages");
    if (pages == .null) return error.Unreadable;
    try reader.node(pages, .{}, 0);
    return reader.lines.items;
}
