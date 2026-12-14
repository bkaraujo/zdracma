//! `id.zig`, `text.zig` and `refusal.zig`.
const std = @import("std");
const ids = @import("id.zig");
const spaces = @import("text.zig");
const refusal = @import("refusal.zig");
const messages = @import("messages.zig");

const equal = std.testing.expectEqual;
const strings = std.testing.expectEqualStrings;

test "writes and reads an id" {
    const id = ids.random(std.testing.io);
    var buffer: [36]u8 = undefined;
    const text = ids.text(id, &buffer);
    try equal(@as(u8, '4'), text[14]);
    try equal(id, ids.parse(text).?);
    for ([_][]const u8{ "", &@as([36]u8, @splat('x')), "00000000_0000-0000-0000-000000000000", "0000000z-0000-0000-0000-000000000000" }) |bad| {
        try equal(@as(?ids.Id, null), ids.parse(bad));
    }
}

test "strips the Unicode spaces and counts code points" {
    try strings("a", spaces.strip("\u{00A0} a \u{3000}\t"));
    try strings("", spaces.strip("  "));
    try std.testing.expect(spaces.isBlank(" \u{2003} "));
    try std.testing.expect(!spaces.isBlank(" a"));
    try equal(@as(usize, 4), spaces.length("ação"));
    try equal(@as(usize, 2), spaces.length("\xff\xfe"));
}

test "renders a refusal with its parameters" {
    const catalog = try messages.load(std.testing.allocator, std.testing.io, "application.yaml");
    defer catalog.deinit(std.testing.allocator);
    var buffer: [128]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buffer);
    const closed = refusal.Refusal.rule("ledger.closed").with("year", .{ .plain = 2026 }).with("month", .{ .code = 9 }).at(3);
    try closed.render(&w, catalog, .pt_BR);
    try strings("Posição fechada até 2026/09", w.buffered());
    try equal(@as(?u16, 3), closed.leg);
    w = .fixed(&buffer);
    try refusal.Refusal.notFound("account.not_found").with("id", .{ .id = @splat(0) }).render(&w, catalog, .pt_BR);
    try strings("Conta não encontrada '00000000-0000-0000-0000-000000000000'", w.buffered());
    w = .fixed(&buffer);
    try refusal.Refusal.validation("transaction.split.too_large").with("max", .{ .money = 100 }).render(&w, catalog, .pt_BR);
    try strings("Nenhuma perna da transação deve passar de R$ 1,00", w.buffered());
    w = .fixed(&buffer);
    try refusal.Refusal.rule("account.name.duplicate").with("name", .{ .text = "Banco" }).render(&w, catalog, .pt_BR);
    try strings("A categoria \"Banco\" já existe neste grupo", w.buffered());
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
