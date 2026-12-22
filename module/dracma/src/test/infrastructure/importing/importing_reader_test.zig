//! The reader of a file: what it takes for a PDF, what for the CSV of Flash, and what it refuses.
const std = @import("std");
const Allocator = std.mem.Allocator;
const equal = std.testing.expectEqual;
const equalText = std.testing.expectEqualStrings;
const gpa = std.testing.allocator;

const flash = @import("infrastructure/importing/layout/flash.zig");
const reader = @import("infrastructure/importing/reader.zig");

/// A PDF of one page that writes each text on a line of its own, from the column 10.
fn pdf(a: Allocator, texts: []const []const u8, trailer: []const u8) ![]const u8 {
    var content: std.ArrayList(u8) = .empty;
    for (texts, 0..) |text, i| try content.print(a, "BT /F1 10 Tf 1 0 0 1 10 {d} Tm ({s}) Tj ET\n", .{ 700 - 20 * i, text });
    const bodies = [_][]const u8{
        "<< /Type /Catalog /Pages 2 0 R >>",
        "<< /Kids [3 0 R] >>",
        "<< /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>",
        "<< /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>",
        try std.fmt.allocPrint(a, "<< /Length {d} >>\nstream\n{s}\nendstream", .{ content.items.len, content.items }),
    };
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(a, "%PDF-1.7\n");
    var offsets: [bodies.len]usize = undefined;
    for (bodies, &offsets, 1..) |body, *offset, number| {
        offset.* = out.items.len;
        try out.print(a, "{d} 0 obj\n{s}\nendobj\n", .{ number, body });
    }
    const table = out.items.len;
    try out.print(a, "xref\n0 {d}\n0000000000 65535 f \n", .{bodies.len + 1});
    for (offsets) |offset| try out.print(a, "{d:0>10} 00000 n \n", .{offset});
    try out.print(a, "trailer\n<< /Root 1 0 R {s} >>\nstartxref\n{d}\n%%EOF\n", .{ trailer, table });
    return out.items;
}

fn expectRefused(a: Allocator, key: []const u8, bytes: []const u8) !void {
    try equalText(key, (try reader.read(a, bytes, null)).refused.key);
}

test "reads the CSV and a PDF of a layout it knows" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const csv = "\u{feff}" ++ flash.header ++ "\n17/10/2026,09:00,Recarga,\"R$ 50,00\",Saldo,\"R$ 50,00\"\n" ++
        "18/10/2026,09:00,Isenta,\"R$ 0,00\",Saldo,\"R$ 50,00\"\n";
    try equal(1, (try reader.read(a, csv, null)).done.lines.len);
    // In WinAnsi, `\315` is `Í` and `\323` is `Ó`.
    const sicoob = [_][]const u8{
        "SICOOB",
        "EXTRATO CONTA CORRENTE",
        "PER\\315ODO: 01/10/2026 - 31/10/2026",
        "HIST\\323RICO DE MOVIMENTA\\307\\303O",
        "SALDO ANTERIOR",
    };
    const refused = try reader.read(a, try pdf(a, &sicoob, ""), null);
    try equalText("import.layout", refused.refused.key);
    const santander = [_][]const u8{ "EXTRATO DE CONTA", "DETALHE DOS MOVIMENTOS", "Per\\355odo: 01/11/2026 a 30/11/2026", "Saldo inicial", "1,00" };
    const read = try reader.read(a, try pdf(a, &santander, ""), null);
    try equal(@as(i64, 0), read.done.declared.cents);
}

test "refuses what it cannot read, and wipes the password" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try expectRefused(a, "import.file.required", "");
    try expectRefused(a, "import.file.too_large", try a.alloc(u8, reader.size_max + 1));
    try expectRefused(a, "import.unreadable", "\xff\xfe");
    try expectRefused(a, "import.layout", "a,b\n1,2\n");
    try expectRefused(a, "import.layout", flash.header ++ "\n");
    try expectRefused(a, "import.unreadable", "%PDF-1.7 broken");
    try expectRefused(a, "import.layout", try pdf(a, &.{"nothing known"}, ""));
    const key = "(0123456789012345678901234567890123456789012345678)";
    const locked = try pdf(a, &.{"x"}, "/Encrypt << /Filter /Standard /R 2 /P -4 /O " ++ key ++ " /U " ++ key ++ " >>");
    try expectRefused(a, "import.password", locked);
    var password = "segredo".*;
    try equalText("import.password", (try reader.read(a, locked, &password)).refused.key);
    try equal(@as([7]u8, @splat(0)), password);
}

test "gives up when there is no memory" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const bytes = try pdf(arena.allocator(), &.{"x"}, "");
    var failing: std.testing.FailingAllocator = .init(gpa, .{ .fail_index = 0 });
    try std.testing.expectError(error.OutOfMemory, reader.read(failing.allocator(), bytes, null));
}
