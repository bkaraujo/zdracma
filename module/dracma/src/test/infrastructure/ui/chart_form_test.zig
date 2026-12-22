//! The chart of accounts: the dialog of an account, new or changed, and its inactivation. Apart from
//! `chart_screen_test.zig` so the tests run in parallel: see `build/test_runner.zig`.
const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;

const desks = @import("support/desk.zig");
const Desk = desks.Desk;
const fake = @import("support/fake.zig");

var canvas: fake.Canvas(desks.width, desks.height, desks.width) = .{};

test "a new account: refused, then saved; a change; inactivate and back" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.chart);
    try desk.expand();
    const before = desk.application.book.?.ledger().chart.accounts.count();
    try desk.click(desks.tools.child("action"));

    const charts = @import("support/chart.zig");
    const chart = charts.chart;
    const form = charts.form;
    const rows = charts.rows;
    try expect(chart(&desk).form.open);
    try desk.click(form.child("name"));
    try desk.write("X");
    try desk.click(form.child("actions").child("save"));
    try expect(chart(&desk).form.said.len > 0);
    try desk.check("chart_form", canvas.surface());
    try desk.click(form.child("name"));
    try desk.write("Pets");
    try desk.click(charts.parent_field);
    try desk.click(charts.parent_rows.at(0));
    try expect(chart(&desk).form.parent != null);
    try desk.click(charts.type_field);
    try desk.click(charts.type_rows.at(8));
    try expect(chart(&desk).form.parent != null);
    try desk.click(charts.type_field);
    try desk.write("bancária");
    try desk.key(.enter);

    const kind = @import("domain/ledger/kind.zig");
    try equal(kind.Type.bank, chart(&desk).form.type);
    try expect(chart(&desk).form.parent == null);
    try desk.click(charts.type_field);
    try desk.click(charts.type_rows.at(1));
    try equal(kind.Type.cash, chart(&desk).form.type);
    try desk.click(form.child("actions").child("save"));
    try equal(before, desk.application.book.?.ledger().chart.accounts.count());
    try expect(chart(&desk).form.open);
    try desk.click(form.child("actions").child("cancel"));
    try expect(!chart(&desk).form.open);
    try desk.click(rows.at(2).at(2).child("add"));
    try equal(kind.Type.cash, chart(&desk).form.type);
    try expect(chart(&desk).form.parent == null);
    try desk.click(form.child("actions").child("cancel"));
    try desk.click(rows.at(1).at(2).child("add"));
    try desk.click(form.child("name"));
    try desk.write("Poupança");
    try desk.click(form.child("actions").child("save"));
    try equal(before + 1, desk.application.book.?.ledger().chart.accounts.count());
    try desk.click(rows.at(1).at(2).child("edit"));
    try expect(chart(&desk).form.editing != null);
    try desk.key(.escape);
    try expect(!chart(&desk).form.open);
    try desk.click(rows.at(1).at(2).child("edit"));
    try desk.click(form.child("name"));
    try desk.write("s");
    try desk.click(form.child("actions").child("save"));
    try expect(!chart(&desk).form.open);
    const renamed = charts.accountNamed(&desk.application.book.?.ledger().chart, "sContas bancárias");

    const ids = @import("domain/shared/id.zig");
    try expect(!std.mem.eql(u8, &renamed, &@as(ids.Id, @splat(0))));
    try desk.click(rows.at(1).at(2).child("freeze"));
    try expect(desk.application.book.?.ledger().chart.get(charts.rowAccount(&desk, 1).?).inactive);
    try desk.click(rows.at(1).at(2).child("freeze"));
    try expect(!desk.application.book.?.ledger().chart.get(charts.rowAccount(&desk, 1).?).inactive);
}
