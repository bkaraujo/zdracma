const std = @import("std");
const Allocator = std.mem.Allocator;
const equalText = std.testing.expectEqualStrings;
const fails = std.testing.expectError;

const scss = @import("lang/scss.zig");

/// Sheets in memory, each a name and its text.
const Files = struct {
    list: []const [2][]const u8,

    fn source(self: *const Files) scss.Source {
        return .{ .context = @constCast(self), .call = read };
    }

    fn read(context: *anyopaque, _: Allocator, name: []const u8) anyerror!?[]const u8 {
        const self: *const Files = @ptrCast(@alignCast(context));
        for (self.list) |file| {
            if (std.mem.eql(u8, file[0], name)) return if (std.mem.eql(u8, file[1], "broken")) error.InputOutput else if (std.mem.eql(u8, file[1], "full")) error.OutOfMemory else file[1];
        }
        return null;
    }
};

const features: Files = .{ .list = &.{
    .{ "features.scss", @embedFile("fixtures/scss/features.scss") },
    .{ "parts/_look.scss", @embedFile("fixtures/scss/parts/_look.scss") },
    .{ "parts/tools.sass", @embedFile("fixtures/scss/parts/tools.sass") },
    .{ "parts/_open.scss", @embedFile("fixtures/scss/parts/_open.scss") },
} };

test "the whole subset, as the official Sass writes it" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var sheets: scss.Sheets = .{ .inner = features.source() };
    const found = (try sheets.source().read(arena.allocator(), "features.css")).?;
    try equalText(@embedFile("fixtures/scss/features.css"), found);
}

test "asked for CSS: the file itself, else its sheet in one syntax or the other, else nothing" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const files: Files = .{ .list = &.{ .{ "a.css", "x" }, .{ "a.scss", "a { b: c }" }, .{ "b.sass", "a\n  b: c" }, .{ "c.scss", "}" } } };
    var sheets: scss.Sheets = .{ .inner = files.source() };
    const source = sheets.source();
    try equalText("x", (try source.read(a, "a.css")).?);
    try equalText("a { b: c }", (try source.read(a, "a.scss")).?);
    try equalText("a {\n    b: c;\n}\n", (try source.read(a, "b.css")).?);
    try std.testing.expect(try source.read(a, "d.css") == null);
    try std.testing.expect(try source.read(a, "d.js") == null);
    try fails(error.Syntax, source.read(a, "c.css"));
    try equalText("c.scss", sheets.position.file);
}

test "what is compiled by itself: sheets, but not those only others use" {
    try std.testing.expect(scss.compiles("app.scss") and scss.compiles("in/app.sass"));
    try std.testing.expect(!scss.compiles("in/_app.scss") and !scss.compiles("app.css"));
}

/// Compiles `text` as `main.scss` (`main.sass` when `indented`).
fn compile(a: Allocator, text: []const u8, indented: bool, position: *scss.Position) ![]const u8 {
    const files: Files = .{ .list = &.{
        .{ "loop.scss", "@use 'back';" },
        .{ "_back.scss", "@use 'loop';" },
        .{ "broken.scss", "broken" },
        .{ "full.scss", "full" },
        .{ "look.scss", "$a: 1; @mixin m { x: y } @function f() { @return 1; }" },
        .{ "bad.scss", "\n\na { b: $c }" },
    } };
    return scss.compile(a, files.source(), if (indented) "main.sass" else "main.scss", text, position);
}

const Refusal = struct { scss.Error, []const u8 };

const refusals = [_]Refusal{
    // The text.
    .{ error.Syntax, "a { b: c" },               .{ error.Syntax, "a { b: c } }" },          .{ error.Syntax, "/* a" },
    .{ error.Syntax, "a { b: \"c }" },           .{ error.Syntax, "a { b: (c }" },           .{ error.Syntax, "a { b: c) }" },
    .{ error.Syntax, "a { b }" },                .{ error.Syntax, "{ }" },                   .{ error.Syntax, "a { : c }" },
    .{ error.Syntax, "a { b: (c" },              .{ error.Syntax, "a { b: \"#{c\" }" },
    .{ error.Unsupported, "a { font: { b: c } }" }, .{ error.OutsideRule, "b: c;" },         .{ error.OutsideRule, "&-a { b: c }" },
    // The subset.
    .{ error.Unsupported, "a { @extend b; }" },  .{ error.Unsupported, "%a { b: c }" },      .{ error.Unsupported, "@forward 'look';" },
    .{ error.Unsupported, "@import 'look';" },   .{ error.Unsupported, "@while true { }" },  .{ error.Unsupported, "@use 'look' with ($a: 2);" },
    .{ error.Unsupported, "@use 'sass:math' as *;" }, .{ error.Unsupported, "@mixin m($a...) { } a { @include m; }" },
    .{ error.Unsupported, "@mixin m { } a { @include m() using ($b) { } }" },
    // Values.
    .{ error.Syntax, "a { b: }" },               .{ error.Syntax, "a { b: 1 + }" },          .{ error.Syntax, "a { b: $ }" },
    .{ error.Syntax, "a { b: + }" },             .{ error.Syntax, "a { b: 1 = 2 }" },        .{ error.Syntax, "a { b: (c: 1, d) }" },
    .{ error.UnknownVariable, "a { b: $c }" },   .{ error.UnknownVariable, "$a: 1 !global;" }, .{ error.WrongType, "a { b: (c: 1) }" },
    .{ error.WrongType, "a { b: true + 1 }" },   .{ error.WrongType, "a { b: c * 2 }" },     .{ error.WrongType, "a { b: 2 - c }" },
    .{ error.WrongType, "a { b: 1 < c }" },      .{ error.IncompatibleUnits, "a { b: 1px + 1em }" },
    .{ error.IncompatibleUnits, "a { b: 1px * 1px }" }, .{ error.DivisionByZero, "a { b: 1 % 0 }" },
    // Functions.
    .{ error.WrongArguments, "a { b: percentage() }" }, .{ error.WrongArguments, "a { b: percentage(1, 2) }" },
    .{ error.IncompatibleUnits, "a { b: percentage(1px) }" }, .{ error.WrongType, "a { b: mix(1, 2) }" },
    .{ error.IncompatibleUnits, "a { b: mix(#000, #FFF, 1) }" }, .{ error.OutOfRange, "a { b: rgba(#000, 2) }" },
    .{ error.OutOfRange, "a { b: rgba(#000, -1) }" }, .{ error.OutOfRange, "a { b: nth(1 2, 3) }" },
    .{ error.OutOfRange, "a { b: nth(1 2, 0) }" }, .{ error.OutOfRange, "a { b: nth(1 2, 1.5) }" },
    .{ error.WrongType, "a { b: map-get(1, 2) }" }, .{ error.WrongType, "a { b: map-get(1 2, 2) }" },
    .{ error.WrongType, "a { b: quote(1) }" },   .{ error.WrongType, "a { b: unquote(1) }" },
    .{ error.DivisionByZero, "@use 'sass:math'; a { b: math.div(1, 0) }" },
    .{ error.IncompatibleUnits, "@use 'sass:math'; a { b: math.div(1, 1px) }" },
    .{ error.UnknownFunction, "@use 'sass:math'; a { b: math.other(1) }" },
    .{ error.UnknownVariable, "@use 'sass:math'; a { b: math.$pi }" },
    .{ error.Syntax, "@function f() { $a: 1; } a { b: f() }" },
    .{ error.OutsideRule, "@function f() { b: c; } a { b: f() }" },
    .{ error.TooDeep, "@function f() { @return f(); } a { b: f() }" },
    // Modules.
    .{ error.UnknownModule, "a { b: look.$a }" }, .{ error.UnknownModule, "a { @include look.m; }" }, .{ error.UnknownModule, "@use 'sass:selector';" },
    .{ error.UnknownFunction, "@use 'look'; a { b: look.g() }" }, .{ error.Syntax, "@use 'look'; a { b: look.f }" },
    .{ error.UnknownVariable, "@use 'look'; a { b: look.$b }" }, .{ error.UnknownMixin, "@use 'look'; a { @include look.n; }" },
    .{ error.UnknownMixin, "@use 'sass:math'; a { @include math.m; }" }, .{ error.UnknownMixin, "@use 'look' as *; a { @include n; }" },
    .{ error.UnknownVariable, "@use 'look' as *; a { b: $b }" },
    .{ error.FileNotFound, "@use 'none';" },     .{ error.CircularUse, "@use 'loop';" },     .{ error.ReadFailed, "@use 'broken';" },
    .{ error.OutOfMemory, "@use 'full';" },      .{ error.Syntax, "@use look;" },            .{ error.Syntax, "@use;" },
    // Mixins and flow.
    .{ error.WrongArguments, "@mixin m($a) { } a { @include m; }" }, .{ error.WrongArguments, "@mixin m { } a { @include m(1); }" },
    .{ error.WrongArguments, "@mixin m($a) { } a { @include m($b: 1); }" }, .{ error.WrongArguments, "@mixin m($a) { } a { @include m(1, $a: 2); }" },
    .{ error.Syntax, "@mixin m(a) { } a { @include m(1); }" }, .{ error.Syntax, "@mixin;" }, .{ error.Syntax, "@mixin { }" },
    .{ error.Syntax, "@mixin m { @return 1; } a { @include m; }" }, .{ error.Syntax, "@mixin m { @content; } a { @include m { @return 1; } }" },
    .{ error.Syntax, "a { @return 1; }" },       .{ error.Syntax, "@media print { @return 1; }" },
    .{ error.Syntax, "@if true;" },              .{ error.Syntax, "@else { }" },             .{ error.Syntax, "@if false { } @else unless true { }" },
    .{ error.Syntax, "@each $a in 1 2;" },       .{ error.Syntax, "@each $a of 1 { }" },     .{ error.Syntax, "@each a in 1 { }" },
    .{ error.Syntax, "@for $a from 1 to 2;" },   .{ error.Syntax, "@for $a in 1 { }" },      .{ error.Syntax, "@for $a from 1 { }" },
    .{ error.WrongType, "@for $a from b to 2 { }" }, .{ error.TooLong, "@for $a from 1 to 2000000 { }" },
};

test "what is not of the subset, or is wrong, is refused with its reason" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    for (refusals) |refusal| {
        var position: scss.Position = .{};
        errdefer std.log.err("{s}", .{refusal[1]});
        try fails(refusal[0], compile(arena.allocator(), refusal[1], false, &position));
    }
}

test "an error says its file and line" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var position: scss.Position = .{};
    const deep: [65]u8 = @splat('{');
    try fails(error.TooDeep, compile(arena.allocator(), &deep, false, &position));
    try fails(error.UnknownVariable, compile(arena.allocator(), "a {\n  b: 1;\n  /*\n */ c: $d;\n}", false, &position));
    try std.testing.expectEqual(@as(usize, 4), position.line);
    try fails(error.Syntax, compile(arena.allocator(), "a {\n  b: 1;\n  c d\n}", false, &position));
    try std.testing.expectEqual(@as(usize, 3), position.line);
    try fails(error.UnknownVariable, compile(arena.allocator(), "@use 'bad';", false, &position));
    try equalText("bad.scss", position.file);
    try std.testing.expectEqual(@as(usize, 3), position.line);
    try fails(error.UnknownVariable, compile(arena.allocator(), "a\n  b: 1\n  // c\n  c: $d", true, &position));
    try std.testing.expectEqual(@as(usize, 4), position.line);
}

test "the indented syntax refuses what its indentation doesn't close" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var position: scss.Position = .{};
    for ([_][]const u8{ "  a\n    b: c", "a\n    b: c\n  d: e", "a,", "a\n  b: 'c" }) |text| {
        try fails(error.Syntax, compile(arena.allocator(), text, true, &position));
    }
    try equalText("", try compile(arena.allocator(), "", true, &position));
}

test "a sheet used twice is written once, and one with nothing to say is empty" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var position: scss.Position = .{};
    try equalText("a {\n    b: 1 1;\n}\n", try compile(arena.allocator(), "@use 'look'; @use 'look' as l; a { b: look.$a l.f() } c { }", false, &position));
    try equalText("@import url(a.css);\n@import \"b.css\";\n@import \"//c\";\n", try compile(arena.allocator(), "@import url(a.css); @import \"b.css\"; @import \"//c\";", false, &position));
}
