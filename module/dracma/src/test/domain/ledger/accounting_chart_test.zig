//! `accounting/kind.zig`, `accounting/chart.zig` and `accounting/chart_edit.zig`.
const std = @import("std");
const Allocator = std.mem.Allocator;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const gpa = std.testing.allocator;
const strings = std.testing.expectEqualStrings;

const book = @import("../fixture.zig");
const charts = @import("domain/ledger/chart.zig");
const edit = @import("domain/ledger/chart_edit.zig");
const kind = @import("domain/ledger/kind.zig");
const Id = @import("domain/shared.zig").id.Id;

const State = struct {
    chart: charts.Chart,
    arena: std.heap.ArenaAllocator,

    fn init() !State {
        return .{ .chart = try book.chart(gpa), .arena = .init(gpa) };
    }

    fn deinit(self: *State) void {
        self.arena.deinit();
        self.chart.deinit();
    }

    fn create(self: *State, spec: edit.CreateSpec) !?[]const u8 {
        return self.apply(try edit.create(&self.chart, self.arena.allocator(), spec));
    }

    fn update(self: *State, spec: edit.UpdateSpec) !?[]const u8 {
        return self.apply(try edit.update(&self.chart, self.arena.allocator(), spec));
    }

    /// The key of the refusal, or null when written.
    fn apply(self: *State, outcome: anytype) !?[]const u8 {
        switch (outcome) {
            .done => |account| try self.chart.put(account),
            .refused => |refused| return refused.key,
        }
        return null;
    }

    fn name(self: *State, id: Id) []const u8 {
        return self.chart.find(id).?.name;
    }

    fn inactivate(self: *State, id: Id, inactive: bool) void {
        var account = self.chart.find(id).?.*;
        account.inactive = inactive;
        self.chart.put(account) catch unreachable;
    }
};

fn expectKey(expected: []const u8, actual: ?[]const u8) !void {
    try strings(expected, actual orelse return error.Written);
}

fn expectDone(actual: ?[]const u8) !void {
    try equal(@as(?[]const u8, null), actual);
}

fn new(id: u32, parent: ?Id, t: kind.Type, name: []const u8) edit.CreateSpec {
    return .{ .id = book.id(id), .parent = parent, .type = t, .name = name };
}

fn change(id: Id, parent: ?Id, t: kind.Type, name: []const u8) edit.UpdateSpec {
    return .{ .id = id, .parent = parent, .type = t, .name = name };
}

test "gives each type its flags and code" {
    try equal(kind.Nature.finance, kind.flags(.bank).nature);
    try expect(kind.flags(.bank).default_statement and kind.flags(.bank).statement);
    try expect(!kind.flags(.cash).default_statement and kind.flags(.broker).statement and kind.flags(.credit).statement);
    try expect(kind.flags(.asset).balance_sheet and kind.flags(.liability).balance_sheet);
    try expect(kind.flags(.equity).reversed and !kind.flags(.equity).evolution);
    try expect(kind.flags(.expense).evolution and !kind.flags(.expense).reversed and !kind.flags(.expense).revenue);
    try expect(kind.flags(.income).reversed and kind.flags(.income).evolution and kind.flags(.income).revenue);
    try strings("LIABILITY", kind.code(.liability));
}

test "refuses what a new account may not be" {
    var state: State = try .init();
    defer state.deinit();
    try expectKey("account.parent.required", try state.create(new(100, null, .asset, "Nova")));
    for ([_][]const u8{ "a", " a ", "a  " }) |name| {
        try expectKey("account.name.min_length", try state.create(new(100, book.banks, .bank, name)));
    }
    const long: []const u8 = &@as([61]u8, @splat('x'));
    try expectKey("account.name.too_long", try state.create(new(100, book.banks, .bank, long)));
    try expectKey("account.name.too_long", try state.update(change(book.bank_a, book.banks, .bank, long)));
    try expectKey("account.name.min_length", try state.update(change(book.bank_a, book.banks, .bank, "a")));
    try expectKey("account.not_found", try state.create(new(100, book.id(999), .bank, "Nova")));
    try expectKey("account.parent.not_accounting", try state.create(new(100, book.bank_a, .bank, "Sub")));
    try expectKey("account.type.mismatch", try state.create(new(100, book.banks, .expense, "Sub")));
    try expectKey("account.type.mismatch", try state.create(new(100, book.housing, .cash, "Sub")));
    for ([_][]const u8{ "Banco A", "  banco a ", "BANCÓ A" }) |name| {
        try expectKey("account.name.duplicate", try state.create(new(100, book.banks, .bank, name)));
    }
    try expectDone(try state.create(new(100, book.asset, .asset, "Banco A")));
    try expectDone(try state.create(new(101, book.banks, .cash, long[0..60])));
    try equal(@as(u32, 19), state.chart.find(book.id(101)).?.sequence);
}

test "tells which groups take a type" {
    var state = try State.init();
    defer state.deinit();
    const chart = &state.chart;
    try expect(edit.takes(chart, chart.get(book.banks), .bank));
    try expect(edit.takes(chart, chart.get(book.cards), .credit));
    try expect(!edit.takes(chart, chart.get(book.bank_a), .bank));
    try expect(!edit.takes(chart, chart.get(book.banks), .expense));
    try expect(edit.takes(chart, chart.get(book.housing), .expense));
    try expect(!edit.takes(chart, chart.get(book.housing), .cash));
}

test "edits a root without moving it" {
    var state: State = try .init();
    defer state.deinit();
    try expectDone(try state.update(change(book.asset, null, .asset, "Ativos")));
    try strings("Ativos", state.name(book.asset));
    try expectKey("account.type.mismatch", try state.update(change(book.asset, null, .liability, "Ativos")));
    try expectKey("account.parent.required", try state.update(change(book.banks, null, .asset, "Contas")));
    try expectKey("account.root.not_movable", try state.update(change(book.asset, book.liability, .asset, "Ativos")));
}

test "edits an account, refusing what breaks the chart" {
    var state: State = try .init();
    defer state.deinit();
    try expectDone(try state.update(change(book.bank_a, book.banks, .bank, "Banco Z")));
    try expectKey("account.name.duplicate", try state.update(change(book.bank_b, book.banks, .bank, " bancó z ")));
    try expectDone(try state.update(change(book.bank_b, book.banks, .bank, "BANCO B")));
    try expectKey("account.not_found", try state.update(change(book.id(999), book.banks, .bank, "Nada")));
    try expectKey("account.not_found", try state.update(change(book.bank_a, book.id(999), .bank, "Banco Z")));
    try expectKey("account.parent.not_accounting", try state.update(change(book.bank_a, book.bank_b, .bank, "Banco Z")));
    try expectKey("account.group.not_accounting", try state.update(change(book.banks, book.asset, .cash, "Contas")));
    try expectKey("account.parent.cycle", try state.update(change(book.banks, book.banks, .asset, "Contas")));
    try expectKey("account.type.mismatch", try state.update(change(book.housing, book.income, .income, "Moradia")));
    try expectKey("account.type.mismatch", try state.update(change(book.banks, book.liability, .asset, "Contas")));
    try expectDone(try state.update(change(book.games, book.housing, .expense, "Jogos")));
    try expectKey("account.name.duplicate", try state.update(change(book.games, book.housing, .expense, "Aluguel")));
    state.inactivate(book.games, true);
    try expectDone(try state.update(change(book.games, book.leisure, .expense, "Games")));
    try expect(state.chart.find(book.games).?.inactive);
    state.inactivate(book.asset, true);
    try expectDone(try state.update(change(book.asset, null, .asset, "Ativo")));
    try expect(state.chart.find(book.asset).?.inactive);
}

test "inactivates an account but not a root" {
    var state: State = try .init();
    defer state.deinit();
    try strings("account.root.not_inactivable", edit.inactivate(&state.chart, book.expense, true).refused.key);
    try strings("account.not_found", edit.inactivate(&state.chart, book.id(999), true).refused.key);
    try expect(edit.inactivate(&state.chart, book.banks, true).done.inactive);
    state.inactivate(book.banks, true);
    try expect(state.chart.frozen(book.bank_a));
    try expect(!state.chart.frozen(book.market));
    state.inactivate(book.banks, false);
    try expect(!state.chart.frozen(book.bank_a));
    try expect(!state.chart.frozen(book.id(999)));
}

test "walks the tree" {
    var state: State = try .init();
    defer state.deinit();
    const scratch = state.arena.allocator();
    const tree = &state.chart;
    try equal(kind.Type.asset, tree.accounting(tree.find(book.bank_a).?));
    try equal(kind.Type.liability, tree.accounting(tree.find(book.card).?));
    try equal(book.housing, tree.group(tree.find(book.market).?).?.id);
    try equal(book.housing, tree.group(tree.find(book.housing).?).?.id);
    try expect(tree.group(tree.find(book.expense).?) == null);
    try equal(book.expense, tree.rootOf(tree.find(book.market).?).id);
    try expect(tree.within(book.market, book.expense));
    try expect(tree.within(book.market, book.market));
    try expect(!tree.within(book.market, book.leisure));
    try expect(!tree.within(book.id(999), book.leisure));
    try expect(tree.hasChildren(book.banks) and !tree.hasChildren(book.bank_a));
    const expected = [_]Id{ book.leisure, book.games, book.housing, book.rent, book.market };
    try std.testing.expectEqualSlices(Id, &expected, try tree.expenses(scratch));
    const whole = try tree.ordered(scratch, try tree.rootIds(scratch));
    try equal(tree.accounts.count(), whole.len);
    try std.testing.expectEqualSlices(Id, &.{ book.asset, book.banks, book.bank_a, book.bank_b, book.liability }, whole[0..5]);
}

test "orders sisters by normalized name and then sequence" {
    var state: State = try .init();
    defer state.deinit();
    for ([_][]const u8{ "condomínio", "Água", "agua" }, 100..) |name, id| {
        try state.chart.put(.{ .id = book.id(@intCast(id)), .parent = book.equity, .type = .equity, .name = name });
    }
    const children = try state.chart.children(state.arena.allocator(), book.equity);
    try std.testing.expectEqualSlices(Id, &.{ book.id(101), book.id(102), book.id(100) }, children);
}

/// Hangs `count` accounts one under the other from `from`, with the ids from `first` on, past the rules.
fn chain(state: *State, from: Id, first: u32, count: u32) !void {
    var parent = from;
    for (first..first + count) |id| {
        try state.chart.put(.{ .id = book.id(@intCast(id)), .parent = parent, .type = .expense, .name = "Grupo" });
        parent = book.id(@intCast(id));
    }
}

test "refuses an account deeper than the limit, made or moved" {
    var state: State = try .init();
    defer state.deinit();
    try chain(&state, book.expense, 100, charts.depth_max - 1);
    const above = book.id(100 + charts.depth_max - 2);
    try expectDone(try state.create(new(200, above, .expense, "Última")));
    try equal(@as(usize, charts.depth_max), state.chart.depth(state.chart.get(book.id(200))));
    try expectKey("account.depth.max", try state.create(new(201, book.id(200), .expense, "Funda")));
    // Moradia has accounts under it: alone it would fit.
    try expectKey("account.depth.max", try state.update(change(book.housing, above, .expense, "Moradia")));
    try expectDone(try state.update(change(book.market, above, .expense, "Mercado")));
    // One written before the limit is still renamed, and brought up.
    try chain(&state, book.id(200), 300, 2);
    try expectDone(try state.update(change(book.id(300), book.id(200), .expense, "Antiga")));
    try expectDone(try state.update(change(book.id(300), book.leisure, .expense, "Antiga")));
}

test "walks a chain far deeper than the stack of a fiber" {
    var state: State = try .init();
    defer state.deinit();
    const deep = 1500;
    try chain(&state, book.expense, 1000, deep);
    const scratch = state.arena.allocator();
    const Walk = struct {
        fn run(chart: *const charts.Chart, a: Allocator, found: *[]const Id) void {
            found.* = chart.subtree(a, book.id(1000)) catch &.{};
        }
    };
    var found: []const Id = &.{};
    const thread = try std.Thread.spawn(.{ .stack_size = 512 * 1024 }, Walk.run, .{ &state.chart, scratch, &found });
    thread.join();
    try equal(@as(usize, deep), found.len);
    try equal(book.id(1000 + deep - 1), found[deep - 1]);
}

test "gives a free sequence when the last one is taken" {
    var state: State = try .init();
    defer state.deinit();
    try state.chart.put(.{ .id = book.id(100), .sequence = std.math.maxInt(u32), .parent = book.banks, .type = .bank, .name = "Última" });
    try expectDone(try state.create(new(101, book.banks, .bank, "Nova")));
    try equal(@as(u32, 18), state.chart.find(book.id(101)).?.sequence);
}

test "stops at a parent that is gone" {
    var state: State = try .init();
    defer state.deinit();
    try state.chart.put(.{ .id = book.id(100), .parent = book.id(999), .type = .bank, .name = "Solta" });
    const loose = state.chart.find(book.id(100)).?;
    try equal(kind.Type.bank, state.chart.accounting(loose));
    try expect(state.chart.group(loose) == null);
    state.chart.remove(book.id(100));
    try expect(state.chart.find(book.id(100)) == null);
}

fn fails(allocator: Allocator) !void {
    var chart = try book.chart(allocator);
    defer chart.deinit();
    var arena: std.heap.ArenaAllocator = .init(allocator);
    defer arena.deinit();
    const scratch = arena.allocator();
    _ = try chart.expenses(scratch);
    _ = try edit.create(&chart, scratch, new(100, book.banks, .bank, "Nova"));
    _ = try edit.update(&chart, scratch, change(book.banks, book.asset, .asset, "Contas"));
}

test "survives the lack of memory" {
    try std.testing.checkAllAllocationFailures(gpa, fails, .{});
}

test "a change of a card that gives no days of closing and payment keeps the stored ones" {
    var state: State = try .init();
    defer state.deinit();
    var stored = state.chart.get(book.card).*;
    stored.closing_day = 5;
    stored.due_day = 12;
    try state.chart.put(stored);

    try equal(null, try state.update(.{ .id = book.card, .parent = book.cards, .type = .credit, .name = "Cartão" }));
    try strings("Cartão", state.chart.get(book.card).name);
    try equal(@as(?u8, 5), state.chart.get(book.card).closing_day);
    try equal(@as(?u8, 12), state.chart.get(book.card).due_day);

    try equal(null, try state.update(.{ .id = book.card, .parent = book.cards, .type = .credit, .name = "Cartão", .closing_day = 6, .due_day = 13 }));
    try equal(@as(?u8, 6), state.chart.get(book.card).closing_day);
    try equal(@as(?u8, 13), state.chart.get(book.card).due_day);
}

test "an account written under itself hangs from its root" {
    var chart = try book.chart(gpa);
    defer chart.deinit();
    // As they are read from the bank: each one under the other, in any order.
    const one = book.id(80);
    const two = book.id(81);
    try chart.put(.{ .id = one, .parent = two, .name = "Um", .type = .expense });
    try chart.put(.{ .id = two, .parent = one, .name = "Dois", .type = .expense });
    try std.testing.expectEqual(book.expense, chart.get(two).parent.?);
    try std.testing.expectEqual(two, chart.get(one).parent.?);
    try chart.put(.{ .id = one, .parent = one, .name = "Um", .type = .credit });
    try std.testing.expectEqual(book.liability, chart.get(one).parent.?);
    try chart.put(.{ .id = one, .parent = one, .name = "Um", .type = .bank });
    try std.testing.expectEqual(book.asset, chart.get(one).parent.?);
    chart.remove(book.asset);
    try chart.put(.{ .id = one, .parent = one, .name = "Um", .type = .bank });
    try std.testing.expect(chart.get(one).parent == null);
}
