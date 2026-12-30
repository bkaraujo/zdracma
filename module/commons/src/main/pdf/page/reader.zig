//! Reading the text of a document, page by page.
const std = @import("std");
const Allocator = std.mem.Allocator;

const budgets = @import("pdf/budget/types.zig");
const Error = @import("pdf/encryption/types.zig").Error;
const objects = @import("pdf/object/types.zig");
const Dict = objects.Dict;
const types = @import("pdf/page/types.zig");
const Inherited = types.Inherited;
const Line = types.Line;
const Reader = types.Reader;

/// The most pages read: a document with more is `error.Unreadable`.
const pages_max = 500;

/// The lines of every page, in order. `a` is an arena. An empty `password` opens what only forbids.
pub fn read(a: Allocator, bytes: []const u8, password: []const u8) Error![]const Line {
    return readWithin(a, bytes, password, .{});
}

/// `read`, refusing the document that would spend more than `limits`.
pub fn readWithin(a: Allocator, bytes: []const u8, password: []const u8, limits: budgets.Limits) Error![]const Line {
    var budget: budgets.Budget = .init(a, limits);
    return pagesOf(&budget, bytes, password) catch |err| {
        return if (err == error.OutOfMemory and budget.exhausted) error.Unreadable else err;
    };
}

fn pagesOf(budget: *budgets.Budget, bytes: []const u8, password: []const u8) Error![]const Line {
    var reader: Reader = .{ .file = try .open(budget, bytes, password) };
    const root = (try reader.file.get(reader.file.table.trailer, "Root")).asDict();
    const pages = root.get("Pages");
    if (pages == .null) return error.Unreadable;
    try node(&reader, pages, .{}, 0);
    return reader.lines.items;
}

/// What a page doesn't say comes from its parents.
fn node(self: *Reader, value: objects.Value, inherited: Inherited, depth: u8) Error!void {
    const dict = (try self.file.resolve(value)).asDict();
    var own = inherited;
    const resources = try self.file.get(dict, "Resources");
    if (resources != .null) own.resources = resources.asDict();
    const box = (try self.file.get(dict, "MediaBox")).asArray();
    if (box.len == 4) own.left = box[0].asNumber();
    const kids = (try self.file.get(dict, "Kids")).asArray();
    if (kids.len == 0) return page(self, dict, own);
    if (depth >= 32) return error.Unreadable;
    for (kids) |kid| try node(self, kid, own, depth + 1);
}

fn page(self: *Reader, dict: Dict, inherited: Inherited) Error!void {
    self.pages += 1;
    if (self.pages > pages_max) return error.Unreadable;
    self.glyphs.clearRetainingCapacity();

    const content = @import("pdf/content/types.zig");
    var interpreter: content.Interpreter = .{ .file = &self.file, .resources = inherited.resources, .out = &self.glyphs };
    interpreter.state.ctm = content.Matrix.translation(-inherited.left, 0);
    try interpreter.run(try contents(self, dict));

    const words = @import("pdf/page/words.zig");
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
