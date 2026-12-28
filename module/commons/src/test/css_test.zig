const std = @import("std");
const equal = std.testing.expectEqual;
const equalText = std.testing.expectEqualStrings;
const fails = std.testing.expectError;

const css = @import("lang/css.zig");

const sheet =
    \\@import url("other.css");
    \\/* :root { --row: 1px; } */
    \\@media (max-width: 700px) { :root { --row: 2px; } }
    \\:root {
    \\    --row: 3px; --row: 32px; /* the last one wins; --row: 4px; */
    \\    --on-primary: #FFF;
    \\    --scrim: #0F172A60;
    \\    --quote: "a; b } c \" /*";
    \\    --space-small: 4px; --space-none: 0
    \\}
    \\:root[data-scheme="dark"] { --row: 40px }
;

test "a rule by its selector: neither a comment nor a rule inside another counts" {
    const body = (try css.rule(sheet, ":root")).?;
    try equalText("32px", (try css.property(body, "--row")).?);
    try equalText("\"a; b } c \\\" /*\"", (try css.property(body, "--quote")).?);
    try equalText("0", (try css.property(body, "--space-none")).?);
    try equal(null, try css.property(body, "--other"));
    try equalText("40px", (try css.property((try css.rule(sheet, ":root[data-scheme=\"dark\"]")).?, "--row")).?);
    try equal(null, try css.rule(sheet, "body"));
}

test "the declarations of a body, in order; empty ones are skipped" {
    var declarations: css.Declarations = .{ .body = " a : 1 ;; /* no */ b:2; " };
    const first = (try declarations.next()).?;
    try equalText("a", first.name);
    try equalText("1", first.value);
    const second = (try declarations.next()).?;
    try equalText("b", second.name);
    try equalText("2", second.value);
    try equal(null, try declarations.next());
}

test "what is not closed, or is no declaration, is refused" {
    try fails(error.Syntax, css.rule("a { b: 1;", "a"));
    try fails(error.Syntax, css.rule("/* a", "a"));
    try fails(error.Syntax, css.rule("a { b: \"1; }", "a"));
    try fails(error.Syntax, css.property("b", "b"));
}

test "colors of three, six and eight digits" {
    try equal(css.Rgba{ .r = 255, .g = 0, .b = 170 }, try css.color("#f0A"));
    try equal(css.Rgba{ .r = 37, .g = 99, .b = 235 }, try css.color("#2563EB"));
    try equal(css.Rgba{ .r = 15, .g = 23, .b = 42, .a = 96 }, try css.color("#0F172A60"));
    for ([_][]const u8{ "", "2563EB", "#12", "#25 3EB", "#GGGGGG", "red" }) |text| try fails(error.InvalidValue, css.color(text));
}

test "pixels: whole, in px, and only what fits the type" {
    try equal(@as(i32, -12), try css.pixels(i32, "-12px"));
    try equal(@as(u16, 0), try css.pixels(u16, "0"));
    for ([_][]const u8{ "", "12", "1.5px", "2rem", "px", "-1px", "70000px" }) |text| try fails(error.InvalidValue, css.pixels(u16, text));
}

test "a struct filled while compiling: colors, pixels and the prefix" {
    const Color = struct { r: u8, g: u8, b: u8, a: u8 };
    const Look = struct { on_primary: Color, scrim: Color, row: i32 };
    const look = comptime css.properties(Look, sheet, ":root", "");
    try equal(Look{ .on_primary = .{ .r = 255, .g = 255, .b = 255, .a = 255 }, .scrim = .{ .r = 15, .g = 23, .b = 42, .a = 96 }, .row = 32 }, look);
    const Space = struct { small: u16, none: u16 };
    try equal(Space{ .small = 4, .none = 0 }, comptime css.properties(Space, sheet, ":root", "space-"));
}
