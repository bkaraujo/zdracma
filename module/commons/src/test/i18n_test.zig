const std = @import("std");

const i18n = @import("i18n.zig");
const comparison = @import("i18n/message/comparison.zig");

const formats_pt =
    \\format.money={symbol} {amount}
    \\format.currency.symbol=R$
    \\format.number.thousands=.
    \\format.number.decimal=,
    \\format.date={dd}/{mm}/{year}
    \\format.year_month={month_name} de {year}
    \\format.day_month={dd} de {month_short}
    \\format.month.1=janeiro
    \\format.month.2=fevereiro
    \\format.month.3=março
    \\format.month.4=abril
    \\format.month.5=maio
    \\format.month.6=junho
    \\format.month.7=julho
    \\format.month.8=agosto
    \\format.month.9=setembro
    \\format.month.10=outubro
    \\format.month.11=novembro
    \\format.month.12=dezembro
    \\format.month.short.1=jan.
    \\format.month.short.2=fev.
    \\format.month.short.3=mar.
    \\format.month.short.4=abr.
    \\format.month.short.5=mai.
    \\format.month.short.6=jun.
    \\format.month.short.7=jul.
    \\format.month.short.8=ago.
    \\format.month.short.9=set.
    \\format.month.short.10=out.
    \\format.month.short.11=nov.
    \\format.month.short.12=dez.
    \\
;
const formats_en =
    \\format.money={symbol}{amount}
    \\format.currency.symbol=R$
    \\format.number.thousands=,
    \\format.number.decimal=.
    \\format.date={month}/{day}/{year}
    \\format.year_month={month_name} {year}
    \\format.day_month={month_short} {day}
    \\format.month.1=January
    \\format.month.2=February
    \\format.month.3=March
    \\format.month.4=April
    \\format.month.5=May
    \\format.month.6=June
    \\format.month.7=July
    \\format.month.8=August
    \\format.month.9=September
    \\format.month.10=October
    \\format.month.11=November
    \\format.month.12=December
    \\format.month.short.1=Jan
    \\format.month.short.2=Feb
    \\format.month.short.3=Mar
    \\format.month.short.4=Apr
    \\format.month.short.5=May
    \\format.month.short.6=Jun
    \\format.month.short.7=Jul
    \\format.month.short.8=Aug
    \\format.month.short.9=Sep
    \\format.month.short.10=Oct
    \\format.month.short.11=Nov
    \\format.month.short.12=Dec
    \\
;
const pt_br = "# comment\nhello=Olá, {name}!\nplain=Pronto\n" ++ formats_pt;
const en_us = formats_en ++ "hello=Hello, {name}!\r\nplain=Ready\nnot a message";

comptime {
    i18n.check(pt_br, en_us);
}

fn fileOf(locale: i18n.Locale) []const u8 {
    return if (locale == .pt_BR) formats_pt else formats_en;
}

fn expectFilled(expected: []const u8, locale: i18n.Locale, template: []const u8, value: i18n.Value) !void {
    var buffer: [128]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buffer);
    try i18n.fill(&w, fileOf(locale), template, &.{.{ .name = "v", .value = value }});
    try std.testing.expectEqualStrings(expected, w.buffered());
}

test "takes the first language spoken, else pt-BR" {
    try std.testing.expectEqual(.en_US, i18n.Locale.from("en_US.UTF-8"));
    try std.testing.expectEqual(.en_US, i18n.Locale.from("fr-FR, EN;q=0.8, pt"));
    try std.testing.expectEqual(.pt_BR, i18n.Locale.from("pt-BR"));
    try std.testing.expectEqual(.pt_BR, i18n.Locale.from("eng"));
    try std.testing.expectEqual(.pt_BR, i18n.Locale.from(""));
}

fn loadFrom(second: []const u8) !i18n.Catalog {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "pt_BR.properties", .data = pt_br });
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "en_US.properties", .data = second });
    return i18n.Catalog.load(std.testing.allocator, std.testing.io, tmp.dir);
}

test "refuses files that differ" {
    try std.testing.expectError(error.Mismatch, loadFrom("hello=Hello, {name}!"));
}

test "writes the message of a key in each language" {
    const catalog = try loadFrom(en_us);
    defer catalog.deinit(std.testing.allocator);
    var buffer: [64]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buffer);
    const args = [_]i18n.Arg{.{ .name = "name", .value = .{ .text = "Ana" } }};
    try catalog.write(&w, .pt_BR, "hello", &args);
    try catalog.write(&w, .en_US, "hello", &args);
    try std.testing.expectEqualStrings("Olá, Ana!Hello, Ana!", w.buffered());
    try std.testing.expectEqualStrings("Ready", catalog.template(.en_US, "plain"));
    try std.testing.expectEqualStrings("no.such", catalog.template(.pt_BR, "no.such"));
}

test "keeps a placeholder without argument and a brace left open" {
    try expectFilled("{other} a {v", .pt_BR, "{other} {v} {v", .{ .text = "a" });
}

test "writes numbers and money as each language does" {
    try expectFilled("-1.234.005", .pt_BR, "{v}", .{ .number = -1234005 });
    try expectFilled("999", .en_US, "{v}", .{ .number = 999 });
    try expectFilled("R$ 1.234,56", .pt_BR, "{v}", .{ .money = .of(123456) });
    try expectFilled("-R$0.05", .en_US, "{v}", .{ .money = .of(-5) });
    try expectFilled("2026/09", .en_US, "2026/{v}", .{ .code = 9 });
}

test "writes dates as each language does" {
    const date = @import("time.zig").date;
    const day: date.Date = .{ .year = 2026, .month = 9, .day = 5 };
    try expectFilled("05/09/2026", .pt_BR, "{v}", .{ .date = day });
    try expectFilled("9/5/2026", .en_US, "{v}", .{ .date = day });
    try expectFilled("setembro de 2026", .pt_BR, "{v}", .{ .year_month = date.monthOf(day) });
    try expectFilled("September 2026", .en_US, "{v}", .{ .year_month = date.monthOf(day) });

    var buffer: [64]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buffer);
    try i18n.format.dayMonth(&w, formats_pt, day);
    try i18n.format.dayMonth(&w, formats_en, day);
    try std.testing.expectEqualStrings("05 de set.Sep 5", w.buffered());
}

test "finds the key on which two files differ" {
    const a = std.testing.allocator;
    try std.testing.expectEqual(null, try comparison.mismatch(a, "a={x} {y}", "a={y} {x}"));
    try std.testing.expectEqualStrings("b", (try comparison.mismatch(a, "a=1\nb=2", "a=1")).?);
    try std.testing.expectEqualStrings("b", (try comparison.mismatch(a, "a=1", "a=1\nb=2")).?);
    try std.testing.expectEqualStrings("a", (try comparison.mismatch(a, "a={x}", "a={y}")).?);
    try std.testing.expectEqualStrings("a", (try comparison.mismatch(a, "a=1", "a={y}")).?);
    try std.testing.expectEqualStrings("a", (try comparison.mismatch(a, "a=1\na=2", "a=1")).?);
    try std.testing.expectEqualStrings("a", (try comparison.mismatch(a, "a=1", "a=1\na=2")).?);
    try std.testing.expectEqual(null, try comparison.mismatch(a, "a={open", "a=b"));
}

test "leaks nothing when the memory ends while comparing" {
    try std.testing.checkAllAllocationFailures(std.testing.allocator, expectSame, .{});
}

fn expectSame(a: std.mem.Allocator) !void {
    try std.testing.expectEqual(null, try comparison.invalid(a, pt_br, en_us));
}

test "asks every file for the keys that format" {
    const a = std.testing.allocator;
    try std.testing.expectEqual(null, try comparison.invalid(a, pt_br, en_us));
    try std.testing.expectEqualStrings("format.money", (try comparison.invalid(a, "a=1", "a=1")).?);
    try std.testing.expectEqual(null, try comparison.mismatch(a, "format.date={dd}", "format.date={day}"));
}

test "lists the pairs of a file by key" {
    const found = comptime i18n.pairs("# c\nb=2\na=1");
    try std.testing.expectEqual(2, found.len);
    try std.testing.expectEqualStrings("a", found[0][0]);
    try std.testing.expectEqualStrings("2", found[1][1]);
}
