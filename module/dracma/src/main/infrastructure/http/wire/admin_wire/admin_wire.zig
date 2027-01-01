//! The functions of `wire/admin_wire`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const health = @import("application/admin.zig").health;
const types = @import("infrastructure/http/wire/admin_wire/types.zig");
const Card = types.Card;
const Health = types.Health;
const Line = types.Line;
const Notice = types.Notice;
const Row = types.Row;
const Totals = types.Totals;

/// The report on the wire; its lists live in `arena`, its texts are the report's.
pub fn of(arena: Allocator, report: health.Report) Allocator.Error!Health {
    const cards = try arena.alloc(Card, report.cards.len);
    for (cards, report.cards) |*card, given| {
        const lines = try arena.alloc(Line, given.lines.len);
        for (lines, given.lines) |*line, from| line.* = .{ .label = from.label, .value = from.value, .level = .of(from.level) };
        card.* = .{ .title = given.title, .note = given.note, .lines = lines };
    }
    const rows = try arena.alloc(Row, report.minutes.len);
    for (rows, report.minutes) |*row, from| row.* = .{
        .time = from.time,
        .total = from.total,
        .ok = from.ok,
        .client = from.client,
        .server = from.server,
        .level = .of(from.level),
        .p50 = from.p50,
        .p95 = from.p95,
        .p99 = from.p99,
    };
    const notices = try arena.alloc(Notice, report.notices.len);
    for (notices, report.notices) |*notice, from| notice.* = .{
        .time = from.time,
        .level = if (from.level == .warning) .warning else .failure,
        .origin = from.origin,
        .text = from.text,
    };
    const totals: ?Totals = if (report.totals) |last|
        .{ .when = last.when, .ledgers = last.ledgers, .fixed = last.fixed, .duration = last.duration, .wrong = last.wrong }
    else
        null;
    return .{ .source = report.source, .updated = report.updated, .cards = cards, .minutes = rows, .notices = notices, .totals = totals };
}

/// The report the server sent; its lists live in `arena`, its texts are the message's.
pub fn reportOf(arena: Allocator, sent: Health) Allocator.Error!health.Report {
    const cards = try arena.alloc(health.Card, sent.cards.len);
    for (cards, sent.cards) |*card, given| {
        const lines = try arena.alloc(health.Line, given.lines.len);
        for (lines, given.lines) |*line, from| line.* = .{ .label = from.label, .value = from.value, .level = from.level.level() };
        card.* = .{ .title = given.title, .note = given.note, .lines = lines };
    }
    const rows = try arena.alloc(health.Row, sent.minutes.len);
    for (rows, sent.minutes) |*row, from| row.* = .{
        .time = from.time,
        .total = from.total,
        .ok = from.ok,
        .client = from.client,
        .server = from.server,
        .level = from.level.level(),
        .p50 = from.p50,
        .p95 = from.p95,
        .p99 = from.p99,
    };
    const notices = try arena.alloc(health.Notice, sent.notices.len);
    for (notices, sent.notices) |*notice, from| notice.* = .{
        .time = from.time,
        .level = if (from.level == .warning) .warning else .failure,
        .origin = from.origin,
        .text = from.text,
    };
    const totals: @FieldType(health.Report, "totals") = if (sent.totals) |last|
        .{ .when = last.when, .ledgers = last.ledgers, .fixed = last.fixed, .duration = last.duration, .wrong = last.wrong }
    else
        null;
    return .{ .source = sent.source, .updated = sent.updated, .cards = cards, .minutes = rows, .notices = notices, .totals = totals };
}
