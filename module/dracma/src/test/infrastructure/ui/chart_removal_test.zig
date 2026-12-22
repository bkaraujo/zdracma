//! The chart of accounts: deleting an account and the list of where its entries go. Apart from
//! `chart_screen_test.zig` so the tests run in parallel: see `build/test_runner.zig`.
const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const strings = std.testing.expectEqualStrings;

const charts = @import("support/chart.zig");
const chart = charts.chart;
const form = charts.form;
const removal = charts.removal;
const rows = charts.rows;
const desks = @import("support/desk.zig");
const Desk = desks.Desk;

test "delete: one with entries asks where they go; cancel; one without entries goes" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.chart);
    try desk.expand();
    const before = desk.application.book.?.ledger().chart.accounts.count();
    try desk.click(rows.at(2).at(2).child("delete"));
    try expect(chart(&desk).removal.account != null);
    try desk.click(removal.child("actions").child("delete"));
    try expect(chart(&desk).removal.said.len > 0);
    try desk.click(removal.child("rebase").at(3));
    try expect(chart(&desk).removal.rebase != null);
    try desk.click(removal.child("actions").child("cancel"));
    try expect(chart(&desk).removal.account == null);
    try desk.click(rows.at(1).at(2).child("delete"));
    try desk.key(.escape);
    try expect(chart(&desk).removal.account == null);
    try desk.click(rows.at(1).at(2).child("add"));
    try desk.click(form.child("name"));
    try desk.write("Poupança");
    try desk.click(form.child("actions").child("save"));
    const row = try charts.rowOf(&desk, "Poupança");
    try desk.click(row.at(2).child("delete"));
    try desk.click(removal.child("actions").child("delete"));
    try equal(before, desk.application.book.?.ledger().chart.accounts.count());
}

test "the list of where the entries go is filtered as it is typed; Enter takes the first account shown" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.chart);
    try desk.expand();
    try desk.click(rows.at(2).at(2).child("delete"));
    try desk.click(removal.child("filter"));
    try desk.write("sAúde");
    const rebase = removal.child("rebase");
    try expect(desk.rect(rebase.at(1)).w > 0);
    try equal(@as(i32, 0), desk.rect(rebase.at(2)).w);
    const ledger = desk.application.book.?.ledger();
    try desk.click(rebase.at(1));
    try strings("Plano de saúde", ledger.chart.get(chart(&desk).removal.rebase.?).name);
    try desk.click(removal.child("filter"));
    try desk.key(.enter);
    const first = chart(&desk).removal.rebase.?;
    try strings("Saúde", ledger.chart.get(first).name);
    for (0..6) |_| try desk.key(.backspace);
    try desk.write("zzz");
    try expect(desk.rect(rebase.child("none")).w > 0);
    try desk.key(.enter);

    const ids = @import("domain/shared/id.zig");
    try expect(ids.eql(first, chart(&desk).removal.rebase.?));
}
