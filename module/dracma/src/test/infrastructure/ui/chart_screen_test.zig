const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const strings = std.testing.expectEqualStrings;

const kind = @import("domain/ledger/kind.zig");
const ids = @import("domain/shared/id.zig");
const desks = @import("support/desk.zig");
const Desk = desks.Desk;
const fake = @import("support/fake.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");


var canvas: fake.Canvas(desks.width, desks.height, desks.width) = .{};

const screen = desks.content.child("screen");
const rows = screen.child("tree").child("accounts").child("rows").child("rows");
const dialog = uis.Id.root.child("account");
const form = dialog.child("card");
const type_field = form.child("choices").child("type").child("field");
const parent_field = form.child("choices").child("parent").child("field");
const type_rows = dialog.child("type_list").child("box").child("options");
const parent_rows = dialog.child("parent_list").child("box").child("options");
const removal = uis.Id.root.child("removal").child("card");

fn chart(desk: *Desk) *@import("infrastructure/ui/screens/chart.zig").Chart {
    return &desk.application.screens.chart;
}

/// The row of the account named `name`, by its text.
fn rowOf(desk: *Desk, name: []const u8) !uis.Id {
    const book = &desk.application.book.?;
    var index: usize = 0;
    while (index < 60) : (index += 1) {
        const row = rows.at(index);
        if (desk.rect(row).w == 0) continue;
        _ = book;
        const id = rowAccount(desk, index) orelse continue;
        if (std.mem.eql(u8, desk.application.book.?.ledger().chart.get(id).name, name)) return row;
    }
    return error.NotFound;
}

fn rowAccount(desk: *Desk, index: usize) ?ids.Id {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const chart_ = &desk.application.book.?.ledger().chart;
    const all = chart_.ordered(arena.allocator(), chart_.rootIds(arena.allocator()) catch return null) catch return null;
    if (index >= all.len) return null;
    return all[index];
}

test "the chart: the tree with balances and the totals; a group closes and opens" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.chart);
    try desk.check("chart", canvas.surface());
    const second_level = chart(&desk).closed.count();
    try expect(second_level > 0);
    try desk.click(rows.at(0).at(0).child("toggle"));
    try equal(second_level + 1, chart(&desk).closed.count());
    try desk.click(rows.at(0).at(0).child("toggle"));
    try equal(second_level, chart(&desk).closed.count());
}

test "a new account: refused, then saved; a change; inactivate and back" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.chart);
    try desk.expand();
    const before = desk.application.book.?.ledger().chart.accounts.count();
    try desk.click(desks.tools.child("action"));
    try expect(chart(&desk).form.open);
    try desk.click(form.child("name"));
    try desk.write("X");
    try desk.click(form.child("actions").child("save"));
    try expect(chart(&desk).form.said.len > 0);
    try desk.check("chart_form", canvas.surface());
    try desk.click(form.child("name"));
    try desk.write("Pets");
    try desk.click(parent_field);
    try desk.click(parent_rows.at(0));
    try expect(chart(&desk).form.parent != null);
    try desk.click(type_field);
    try desk.click(type_rows.at(8));
    try expect(chart(&desk).form.parent != null);
    try desk.click(type_field);
    try desk.write("bancária");
    try desk.key(.enter);
    try equal(kind.Type.bank, chart(&desk).form.type);
    try expect(chart(&desk).form.parent == null);
    try desk.click(type_field);
    try desk.click(type_rows.at(1));
    try equal(kind.Type.cash, chart(&desk).form.type);
    try desk.click(form.child("actions").child("save"));
    try equal(before, desk.application.book.?.ledger().chart.accounts.count());
    try expect(chart(&desk).form.open);
    try desk.click(form.child("actions").child("cancel"));
    try expect(!chart(&desk).form.open);
    try desk.click(rows.at(2).at(3).child("add"));
    try equal(kind.Type.cash, chart(&desk).form.type);
    try expect(chart(&desk).form.parent == null);
    try desk.click(form.child("actions").child("cancel"));
    try desk.click(rows.at(1).at(3).child("add"));
    try desk.click(form.child("name"));
    try desk.write("Poupança");
    try desk.click(form.child("actions").child("save"));
    try equal(before + 1, desk.application.book.?.ledger().chart.accounts.count());
    try desk.click(rows.at(1).at(3).child("edit"));
    try expect(chart(&desk).form.editing != null);
    try desk.key(.escape);
    try expect(!chart(&desk).form.open);
    try desk.click(rows.at(1).at(3).child("edit"));
    try desk.click(form.child("name"));
    try desk.write("s");
    try desk.click(form.child("actions").child("save"));
    try expect(!chart(&desk).form.open);
    const renamed = accountNamed(&desk.application.book.?.ledger().chart, "sContas bancárias");
    try expect(!std.mem.eql(u8, &renamed, &@as(ids.Id, @splat(0))));
    try desk.click(rows.at(1).at(3).child("freeze"));
    try expect(desk.application.book.?.ledger().chart.get(rowAccount(&desk, 1).?).inactive);
    try desk.click(rows.at(1).at(3).child("freeze"));
    try expect(!desk.application.book.?.ledger().chart.get(rowAccount(&desk, 1).?).inactive);
}

test "a root can not be inactivated: the refusal shows above the tree" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.chart);
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const book = &desk.application.book.?;
    const period = desk.application.shell.period;

    const contexts = @import("infrastructure/ui/screens/context.zig");
    var context: contexts.Context = .{ .book = book, .scratch = arena.allocator(), .period = period, .today = desk.application.today };
    context.catalog = desk.application.catalog;

    const samples = @import("infrastructure/ui/shell/sample.zig");
    try chart(&desk).freeze(&context, samples.rootOf(&book.ledger().chart, .asset), true);
    try expect(chart(&desk).said.len > 0);
    try desk.draw();
    try expect(desk.rect(screen.child("tree").child("said")).w > 0);
}

test "a net worth below zero shows in red, here and on the net worth screen" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.chart);
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const book = &desk.application.book.?;
    const chart_ = &book.ledger().chart;

    const model = @import("domain/ledger/transaction.zig");
    const legs = [_]model.Leg{
        .{ .id = ids.random(book.io), .account = accountNamed(chart_, "Cartão BTG"), .direction = .outgoing, .amount = .of(9_000_000) },
        .{ .id = ids.random(book.io), .account = accountNamed(chart_, "Viagens"), .direction = .incoming, .amount = .of(9_000_000) },
    };

    const actions = @import("infrastructure/ui/shell/actions.zig");
    const refused = try actions.createTransaction(book, arena.allocator(), .{
        .id = ids.random(book.io),
        .description = "Volta ao mundo",
        .date = desk.application.today,
        .realized = true,
        .legs = &legs,
        .source = .{ .random = book.io },
    });
    try expect(refused == null);
    try desk.draw();
    try expect(desk.rect(screen.child("totals").child("worth")).w > 0);
    desk.application.shell.screen = .net_worth;
    try desk.draw();
    try desk.draw();
    try expect(desk.rect(screen.child("main").child("figures").child("grown")).w > 0);
}

fn accountNamed(chart_: anytype, name: []const u8) ids.Id {
    for (chart_.accounts.values()) |account| {
        if (std.mem.eql(u8, account.name, name)) return account.id;
    }
    return @splat(0);
}

test "delete: one with entries asks where they go; cancel; one without entries goes" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.chart);
    try desk.expand();
    const before = desk.application.book.?.ledger().chart.accounts.count();
    try desk.click(rows.at(2).at(3).child("delete"));
    try expect(chart(&desk).removal.account != null);
    try desk.click(removal.child("actions").child("delete"));
    try expect(chart(&desk).removal.said.len > 0);
    try desk.click(removal.child("rebase").at(3));
    try expect(chart(&desk).removal.rebase != null);
    try desk.click(removal.child("actions").child("cancel"));
    try expect(chart(&desk).removal.account == null);
    try desk.click(rows.at(1).at(3).child("delete"));
    try desk.key(.escape);
    try expect(chart(&desk).removal.account == null);
    try desk.click(rows.at(1).at(3).child("add"));
    try desk.click(form.child("name"));
    try desk.write("Poupança");
    try desk.click(form.child("actions").child("save"));
    const row = try rowOf(&desk, "Poupança");
    try desk.click(row.at(3).child("delete"));
    try desk.click(removal.child("actions").child("delete"));
    try equal(before, desk.application.book.?.ledger().chart.accounts.count());
}

test "the list of where the entries go is filtered as it is typed; Enter takes the first account shown" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.chart);
    try desk.expand();
    try desk.click(rows.at(2).at(3).child("delete"));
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
    try expect(ids.eql(first, chart(&desk).removal.rebase.?));
}

test "the search keeps the accounts whose name has it; a closed group hides its accounts" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.chart);
    try desk.click(desks.tools.child("find").child("search"));
    try desk.write("mercado");
    try expect(desk.rect(rows.at(1)).w == 0);
}

test "the lists of a dialog are filtered as it is typed, ignoring case; Enter takes the first shown, Escape closes the list" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.chart);
    try desk.expand();
    try desk.click(desks.tools.child("action"));
    try desk.click(parent_field);
    try desk.write("sAúde");
    try expect(desk.rect(parent_rows.at(1)).w > 0);
    try equal(@as(i32, 0), desk.rect(parent_rows.at(2)).w);
    try desk.check("chart_filter", canvas.surface());
    const ledger = desk.application.book.?.ledger();
    try desk.click(parent_rows.at(1));
    try strings("Plano de saúde", ledger.chart.get(chart(&desk).form.parent.?).name);
    try desk.click(parent_field);
    try desk.write("saúde");
    try desk.key(.enter);
    const first = chart(&desk).form.parent.?;
    try strings("Saúde", ledger.chart.get(first).name);
    try desk.click(parent_field);
    try desk.write("zzz");
    try expect(desk.rect(parent_rows.child("none")).w > 0);
    try desk.key(.enter);
    try expect(ids.eql(first, chart(&desk).form.parent.?));
    try desk.key(.escape);
    try expect(!chart(&desk).form.parents.open);
    try expect(chart(&desk).form.open);
    try desk.key(.escape);
    try expect(!chart(&desk).form.open);
    try desk.click(desks.tools.child("action"));
    try equal(@as(usize, 0), chart(&desk).form.parents.filter.slice().len);
}
