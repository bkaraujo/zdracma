const std = @import("std");
const equalText = std.testing.expectEqualStrings;
const expect = std.testing.expect;

const signup_code = @import("application/access.zig").signup_code;

test "a code has 8 characters that are not read one for another, shown with a dash" {
    var source: std.Random.DefaultPrng = .init(1);
    const code = signup_code.made(source.random());
    for (code) |character| try expect(std.mem.findScalar(u8, "01OIL", character) == null);
    try equalText(&code, &signup_code.typed(&signup_code.shown(code)).?);
    try equalText("ABCD-9AB9", &signup_code.shown("ABCD9AB9".*));
    try expect(!std.mem.eql(u8, &code, &signup_code.made(source.random())));
}

test "what is typed counts without its dash and in any case; what cannot be a code is none" {
    try equalText("K7QM4XPD", &signup_code.typed("k7qm-4xpd").?);
    try equalText("K7QM4XPD", &signup_code.typed(" K7QM 4XPD ").?);
    for ([_][]const u8{ "", "K7QM", "K7QM-4XPDA", "K7QM-4XP0", "K7QM_4XPD" }) |text| try expect(signup_code.typed(text) == null);
    const first = signup_code.hash("K7QM4XPD".*);
    try expect(!std.mem.eql(u8, &first, &signup_code.hash("K7QM4XPE".*)));
}
