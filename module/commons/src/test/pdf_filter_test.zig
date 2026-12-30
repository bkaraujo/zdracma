//! The filters of the streams; the compressed bytes were made with zlib.
const std = @import("std");
const equalText = std.testing.expectEqualStrings;
const refuses = std.testing.expectError;

const Budget = @import("pdf/budget/types.zig").Budget;
const filter = @import("pdf/filter/filter.zig");
const objects = @import("pdf/object/types.zig");

const hello = "\x78\x9c\xf3\x48\xcd\xc9\xc9\xd7\x51\x48\xcb\xcc\x29\x49\x2d\x4a\x4d\x51\x28\xcf\x2f\xca\x49\x01\x00\x53\xaa\x07\xd8";
/// Six rows of three bytes, with the filters 0, 1, 2, 3, 4 and 4 of PNG.
const predicted = "\x78\x9c\x05\xc1\xb1\x01\x00\x30\x0c\x83\x30\x03\x99\xfa\xff\xc1\x95\x86\xf1\x40\x20\xf5\xaa\xdb\xf6\x01\x02\x9f\x00\x33";
const plain = "\x01\x02\x03\x0a\x0b\x0c\x0b\x0c\x0d\x07\x0b\x0e\x0a\x0e\x11\x0a\x0e\x11";
/// A row of the filter 7, which there isn't.
const unknown = "\x78\x9c\x63\x67\x64\x62\x06\x00\x00\x2a\x00\x0e";

fn decode(a: std.mem.Allocator, dict: []const u8, data: []const u8) ![]const u8 {
    var parser: objects.Parser = .{ .a = a, .bytes = dict };
    var budget: Budget = .init(a, .{});
    return filter.decode(&budget, (try parser.value()).asDict(), data);
}

test "decodes each filter" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try equalText("as is", try decode(a, "<< >>", "as is"));
    try equalText("Hello, filtered world", try decode(a, "<< /Filter /FlateDecode >>", hello));
    try equalText("AB", try decode(a, "<< /Filter [/ASCIIHexDecode] >>", "4142>ignored"));
    try equalText("AB", try decode(a, "<< /Filter /ASCIIHexDecode >>", "4142"));
    try equalText("Hello, filtered world", try decode(a, "<< /Filter [/FlateDecode] /DecodeParms [<< /Predictor 1 >>] >>", hello));
}

test "undoes the predictors of PNG" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const dict = "<< /Filter /FlateDecode /DecodeParms << /Predictor 12 /Columns 3 >> >>";
    try equalText(plain, try decode(a, dict, predicted));
    const told = "<< /Filter /FlateDecode /DecodeParms << /Predictor 12 /Columns 3 /Colors 1 /BitsPerComponent 8 >> >>";
    try equalText(plain, try decode(a, told, predicted));
    try refuses(error.Unreadable, decode(a, dict, unknown));
    // The corner is the closest of the three.
    const two = "<< /Filter /FlateDecode /DecodeParms << /Predictor 12 /Columns 2 >> >>";
    try equalText("\x0f\x14\x0a\x0f", try decode(a, two, "\x78\x9c\x63\xe0\x17\x61\xf9\xcd\x00\x00\x02\xa3\x01\x23"));
}

test "refuses what it cannot decode" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try refuses(error.Unreadable, decode(a, "<< /Filter /LZWDecode >>", "x"));
    try refuses(error.Unreadable, decode(a, "<< /Filter /FlateDecode >>", "not zlib"));
    const eight = "/ASCIIHexDecode /ASCIIHexDecode /ASCIIHexDecode /ASCIIHexDecode " ++
        "/ASCIIHexDecode /ASCIIHexDecode /ASCIIHexDecode /ASCIIHexDecode";
    try equalText("", try decode(a, "<< /Filter [" ++ eight ++ "] >>", ">"));
    try refuses(error.Unreadable, decode(a, "<< /Filter [" ++ eight ++ " /ASCIIHexDecode] >>", ">"));
    for ([_][]const u8{ "/Colors 33", "/BitsPerComponent 17", "/Columns 70000" }) |shape| {
        const dict = try std.fmt.allocPrint(a, "<< /Filter /FlateDecode /DecodeParms << /Predictor 12 {s} >> >>", .{shape});
        try refuses(error.Unreadable, decode(a, dict, hello));
    }
    // Room for the window and not for what comes out of it.
    const room = try a.alloc(u8, std.compress.flate.max_window_len + 8);
    var short: std.heap.FixedBufferAllocator = .init(room);
    const flate: objects.Dict = .{ .entries = &.{.{ .key = "Filter", .value = .{ .name = "FlateDecode" } }} };
    var budget: Budget = .init(short.allocator(), .{});
    try refuses(error.OutOfMemory, filter.decode(&budget, flate, hello));
}
