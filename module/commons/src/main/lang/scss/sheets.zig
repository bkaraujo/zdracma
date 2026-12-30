//! Compiles a sheet, and the methods of `Source` and `Sheets`, which find the one to compile.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("lang/scss/types.zig");
const Sheets = types.Sheets;
const Source = types.Source;

/// The CSS of the sheet `name`, whose text is `text`; the ones it uses come from `from`. `a` is an arena. On an
/// error, `position` is where.
pub fn compile(a: Allocator, from: Source, name: []const u8, text: []const u8, position: *types.Position) types.Error![]const u8 {
    var evaluator: types.Evaluator = .{ .a = a, .source = from, .position = position };
    return evaluator.run(name, text);
}

/// Whether `name` is of a sheet to compile: not CSS, nor one only others use (`_name.scss`).
pub fn compiles(name: []const u8) bool {
    const sheet = std.mem.endsWith(u8, name, ".scss") or std.mem.endsWith(u8, name, ".sass");
    return sheet and std.fs.path.basenamePosix(name)[0] != '_';
}

pub fn ask(self: Source, a: Allocator, name: []const u8) anyerror!?[]const u8 {
    return self.call(self.context, a, name);
}

/// `self` must outlive it.
pub fn source(self: *Sheets) Source {
    return .{ .context = self, .call = read };
}

fn read(context: *anyopaque, a: Allocator, name: []const u8) anyerror!?[]const u8 {
    const self: *Sheets = @ptrCast(@alignCast(context));
    if (try self.inner.read(a, name)) |found| return found;
    if (!std.mem.endsWith(u8, name, ".css")) return null;
    for ([_][]const u8{ ".scss", ".sass" }) |extension| {
        const sheet = try std.mem.concat(a, u8, &.{ name[0 .. name.len - 4], extension });
        if (try self.inner.read(a, sheet)) |text| return try compile(a, self.inner, sheet, text, &self.position);
    }
    return null;
}
