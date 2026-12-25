//! `id.zig` and `refusal.zig`.
const std = @import("std");
const equal = std.testing.expectEqual;
const strings = std.testing.expectEqualStrings;

test "writes and reads an id" {
    const ids = @import("domain/shared/id.zig");
    const id = ids.random(std.testing.io);
    var buffer: [36]u8 = undefined;
    const text = ids.text(id, &buffer);
    try equal(@as(u8, '4'), text[14]);
    try equal(id, ids.parse(text).?);
    for ([_][]const u8{ "", &@as([36]u8, @splat('x')), "00000000_0000-0000-0000-000000000000", "0000000z-0000-0000-0000-000000000000" }) |bad| {
        try equal(@as(?ids.Id, null), ids.parse(bad));
    }
}

test "renders a refusal with its parameters" {
    const messages = @import("infrastructure/config/message_files.zig");
    const catalog = try messages.load(std.testing.allocator, std.testing.io, "application.yaml");
    defer catalog.deinit(std.testing.allocator);
    var buffer: [128]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buffer);

    const refusal = @import("domain/shared/refusal.zig");
    const closed = refusal.Refusal.rule("ledger.closed").with("year", .{ .plain = 2026 }).with("month", .{ .code = 9 }).at(3);
    try closed.render(&w, catalog, .pt_BR);
    try strings("Posição fechada até 2026/09", w.buffered());
    try equal(@as(?u16, 3), closed.leg);
    w = .fixed(&buffer);
    try refusal.Refusal.notFound("account.not_found").with("id", .{ .id = @splat(0) }).render(&w, catalog, .pt_BR);
    try strings("Conta não encontrada '00000000-0000-0000-0000-000000000000'", w.buffered());
    w = .fixed(&buffer);
    try refusal.Refusal.validation("transaction.split.too_large").with("max", .{ .money = .of(100) }).render(&w, catalog, .pt_BR);
    try strings("Nenhuma perna da transação deve passar de R$ 1,00", w.buffered());
    w = .fixed(&buffer);
    try refusal.Refusal.rule("account.name.duplicate").with("name", .{ .text = "Banco" }).render(&w, catalog, .pt_BR);
    try strings("A categoria \"Banco\" já existe neste grupo", w.buffered());
}
