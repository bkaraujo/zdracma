const std = @import("std");
const equal = std.testing.expectEqual;
const strings = std.testing.expectEqualStrings;

const spaces = @import("text.zig");

test "strips the Unicode spaces and counts code points" {
    try strings("a", spaces.strip("\u{00A0} a \u{3000}\t"));
    try strings("", spaces.strip("  "));
    try std.testing.expect(spaces.isBlank(" \u{2003} "));
    try std.testing.expect(!spaces.isBlank(" a"));
    try equal(@as(usize, 4), spaces.length("ação"));
    try equal(@as(usize, 2), spaces.length("\xff\xfe"));
}

test "normalizes, capitalizes and composes" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const scratch = arena.allocator();
    try strings("AGUA E LUZ", try spaces.normalize(scratch, "  Água \u{00A0} e\t luz "));
    try strings("BANCO ŒUF Æ 1€", try spaces.normalize(scratch, "Banco\u{0301} œuf æ 1€"));
    try strings("PÃO DE AÇÚCAR ", try spaces.upper(scratch, "pão de açúcar "));
    try strings("São Jó", try spaces.compose(scratch, "Sa\u{0303}o Jo\u{0301}"));
    try strings("é", try spaces.compose(scratch, "e\u{0301}"));
    try strings("", try spaces.compose(scratch, ""));
    for ([_][]const u8{ "\xff", "a\xff" }) |bad| {
        try strings(bad, try spaces.normalize(scratch, bad));
        try strings(bad, try spaces.compose(scratch, bad));
        try strings(bad, try spaces.upper(scratch, bad));
    }
}

test "cuts by letters, and what is not UTF-8 by bytes" {
    try strings("áé", spaces.cut("áéí", 2));
    try strings("áé", spaces.cut("áé", 9));
    try strings("\xff\xfe", spaces.cut("\xff\xfe\xfd", 2));
}
