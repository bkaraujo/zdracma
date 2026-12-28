//! SCSS and Sass (the indented syntax) over CSS: a sheet written in them becomes CSS, which is all the rest of the
//! code reads (`lang/css.zig`, the browser).
//!
//! `Sheets` is a decorator of the place the sheets come from: asked for `app.css`, it answers that file or, when there
//! is none, the CSS of `app.scss` or `app.sass`. Who asks doesn't know which.
//!
//! What there is: variables (`!default`, `!global`), nesting with `&`, `#{}`, `@use` (of sheets, and `sass:math`,
//! `color`, `list`, `map`, `string`), `@mixin`, `@include`, `@content`, `@function`, `@if`, `@else`, `@each`, `@for`,
//! arithmetic, lists and maps, `//`. Refused with `error.Unsupported`: `@extend` and placeholders, `@forward`,
//! `@while`, `@at-root`, `@import` of sheets, `with (…)`, `$rest...`, nested properties. Comments don't go to the CSS.
//! A function that is not here is taken as one of CSS and goes to it as written.
const std = @import("std");
const Allocator = std.mem.Allocator;

const texts = @import("lang/scss_text.zig");
pub const Error = texts.Error;
pub const Position = texts.Position;

/// Where sheets come from, by their name (`/` between folders); null when there is none of that name.
pub const Source = struct {
    context: *anyopaque,
    call: *const fn (context: *anyopaque, a: Allocator, name: []const u8) anyerror!?[]const u8,

    pub fn read(self: Source, a: Allocator, name: []const u8) anyerror!?[]const u8 {
        return self.call(self.context, a, name);
    }
};

/// The CSS of the sheet `name`, whose text is `text`; the ones it uses come from `source`. `a` is an arena. On an
/// error, `position` is where.
pub fn compile(a: Allocator, source: Source, name: []const u8, text: []const u8, position: *Position) Error![]const u8 {
    var evaluator: @import("lang/scss_evaluator.zig").Evaluator = .{ .a = a, .source = source, .position = position };
    return evaluator.run(name, text);
}

/// Whether `name` is of a sheet to compile: not CSS, nor one only others use (`_name.scss`).
pub fn compiles(name: []const u8) bool {
    const sheet = std.mem.endsWith(u8, name, ".scss") or std.mem.endsWith(u8, name, ".sass");
    return sheet and std.fs.path.basenamePosix(name)[0] != '_';
}

/// `inner` with the sheets compiled.
pub const Sheets = struct {
    inner: Source,
    /// Where the last error of a sheet was.
    position: Position = .{},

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
};
