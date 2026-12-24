//! The chart of accounts: the lists of the dialog of an account, filtered as they are typed. Apart from
//! `chart_screen_test.zig` so the tests run in parallel: see `build/test_runner.zig`.
const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const strings = std.testing.expectEqualStrings;

const desks = @import("support/desk.zig");
const Desk = desks.Desk;
const fake = @import("support/fake.zig");

var canvas: fake.Canvas(desks.width, desks.height, desks.width) = .{};

test "the lists of a dialog are filtered as it is typed, ignoring case; Enter takes the first shown, Escape closes the list" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.chart);
    try desk.expand();
    try desk.click(desks.tools.child("action"));

    const charts = @import("support/chart.zig");
    const chart = charts.chart;
    const parent_field = charts.parent_field;
    const parent_rows = charts.parent_rows;
    try desk.click(parent_field);
    try desk.write("sAúde");
    try expect(desk.rect(parent_rows.at(1)).w > 0);
    try equal(@as(i32, 0), desk.rect(parent_rows.at(2)).w);
    try desk.check("chart_filter", canvas.surface());
    const ledger = desk.application.book.?.ledger();
    try desk.click(parent_rows.at(1));
    try strings("Plano de saúde", ledger.chart.get(chart(&desk).form.parent.?).name);
    try desk.click(parent_field);
    try desk.write("saude");
    try desk.key(.enter);
    const first = chart(&desk).form.parent.?;
    try strings("Saúde", ledger.chart.get(first).name);
    try desk.click(parent_field);
    try desk.write("zzz");
    try expect(desk.rect(parent_rows.child("none")).w > 0);
    try desk.key(.enter);

    const ids = @import("domain/shared/id.zig");
    try expect(ids.eql(first, chart(&desk).form.parent.?));
    try desk.key(.escape);
    try expect(!chart(&desk).form.parents.open);
    try expect(chart(&desk).form.open);
    try desk.key(.escape);
    try expect(!chart(&desk).form.open);
    try desk.click(desks.tools.child("action"));
    try equal(@as(usize, 0), chart(&desk).form.parents.filter.slice().len);
}
