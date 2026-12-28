const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;

const ids = @import("domain/shared/id.zig");
const importing = @import("infrastructure/ui/screens/form/importing.zig");
const reviewing = @import("infrastructure/ui/screens/form/importing_review.zig");
const actions = @import("infrastructure/ui/shell/actions.zig");
const desks = @import("support/desk.zig");
const Desk = desks.Desk;
const fake = @import("support/fake.zig");

var canvas: fake.Canvas(desks.width, desks.height, desks.width) = .{};

const screen = desks.content.child("screen");
const file = screen.child("file");
const review = screen.child("review");
const lines = review.child("lines").child("rows").child("rows");
const flash = "module/dracma/src/test/fixtures/flash-statement-2026-10.csv";

fn state(desk: *Desk) *importing.Importing {
    return &desk.application.screens.importing;
}

fn said(desk: *Desk) []const u8 {
    return state(desk).said.text();
}

/// Types `path` and reads it.
fn read(desk: *Desk, path: []const u8) !void {
    try state(desk).path.set(path);
    try desk.click(file.child("read"));
}

test "importing: the file to read, with the password of the PDF" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.importing);
    try desk.check("importing", canvas.surface());
}

test "a file that isn't there, or no path, is said" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.importing);
    try read(&desk, "nowhere.csv");
    try std.testing.expectEqualStrings("Não foi possível ler o arquivo.", said(&desk));
    try read(&desk, "");
    try expect(said(&desk).len > 0);
    try expect(state(&desk).read == null);
}

test "a statement read goes into the account most likely, its lines into review" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.importing);
    try read(&desk, flash);
    try desk.draw();
    try desk.check("importing_review", canvas.surface());
    try expect(state(&desk).read.?.chosen != null);
}

const santander = "module/dracma/src/test/fixtures/santander-invoice-2026-10.pdf";
const accounts = review.child("setup").child("account").child("accounts");
const total = review.child("setup").child("total");
const foot = review.child("foot");

fn chosen(desk: *Desk) reviewing.Chosen {
    return state(desk).read.?.chosen.?;
}

fn idOf(desk: *Desk, name: []const u8) ids.Id {
    const chart = &desk.application.book.?.ledger().chart;
    for (chart.accounts.values()) |account| {
        if (std.mem.eql(u8, account.name, name)) return account.id;
    }
    unreachable;
}

test "the accounts that do not fit a row go to the next" {
    const uis = @import("infrastructure/ui/toolkit/ui.zig");
    const screens = @import("support/screen.zig");
    var shown: screens.Screen = undefined;
    try shown.init(100, 100);
    defer shown.deinit();
    try shown.begin();
    var fitting: reviewing.Fitting = .{ .room = 100, .gap = 10 };
    try fitting.begin(&shown.ui);
    // The third would end at 130; the last is alone however wide.
    for ([_]i32{ 40, 40, 40, 200 }, [_]usize{ 0, 0, 1, 2 }, 0..) |wide, row, index| {
        try fitting.place(&shown.ui, wide);
        try equal(row, fitting.row);
        _ = try shown.ui.leaf(.{ .index = index }, .{ .width = .{ .fixed = wide }, .height = .{ .fixed = 10 } });
    }
    try shown.ui.close();
    _ = try shown.end();
    try equal(@as(i32, 200), shown.rect(uis.Id.root.at(2).at(3)).w);
}

test "the names of the issuers and of the situations" {
    try std.testing.expectEqualStrings("BTG", reviewing.issuerName(.btg));
    try std.testing.expectEqualStrings("Sicoob", reviewing.issuerName(.sicoob));
    try std.testing.expectEqualStrings("Santander", reviewing.issuerName(.santander));
    try std.testing.expectEqualStrings("Flash", reviewing.issuerName(.flash));
    try std.testing.expectEqualStrings("Já no livro", reviewing.situation(.duplicate));
    try std.testing.expectEqualStrings("Mês fechado", reviewing.situation(.closed));
    try std.testing.expectEqualStrings("Nova", reviewing.situation(.new));
}

test "a line is chosen on itself: imported or not, its description and its category" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.importing);
    _ = try actions.freezeAccount(&desk.application.book.?, desk.keep.allocator(), idOf(&desk, "Cursos"), true);
    try read(&desk, flash);
    const first = lines.at(0);
    try desk.click(first.at(4).child("category"));
    try expect(state(&desk).edits.category.open);
    // The list opens over its field.
    const uis = @import("infrastructure/ui/toolkit/ui.zig");
    const field = desk.rect(first.at(4).child("category"));
    const list = desk.rect(uis.Id.root.child("categories").child("box"));
    try expect(list.w > 0 and @abs(list.x - field.x) < 2 and @abs(list.y - field.y) < 2);
    try desk.key(.enter);
    try expect(chosen(&desk).choices[0].category != null);
    try desk.click(first.at(3).child("description"));
    try desk.write("!");
    try expect(std.mem.indexOfScalar(u8, state(&desk).edits.descriptions[0].slice(), '!') != null);
    try desk.click(first.at(0).child("include"));
    try expect(!chosen(&desk).choices[0].include);
    try desk.check("importing_line", canvas.surface());
    try desk.click(foot.child("cancel"));
    try expect(state(&desk).read == null);
}

test "lines without a category are refused by line; once chosen they are written, and read again they are in the book" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.importing);
    try read(&desk, flash);
    // Importar waits for the categories.
    try desk.click(foot.child("import"));
    try expect(state(&desk).done == null);
    const market = idOf(&desk, "Supermercado");
    for (chosen(&desk).choices) |*choice| choice.category = market;
    try desk.draw();
    try desk.click(foot.child("import"));
    try desk.check("importing_done", canvas.surface());
    try equal(@as(usize, 14), state(&desk).done.?.count);
    try desk.click(screen.child("done").child("again"));
    try read(&desk, flash);
    try desk.click(foot.child("import"));
    try expect(state(&desk).done == null);
}

test "another account is chosen; the search keeps the lines with it; Trocar arquivo goes back" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.importing);
    try read(&desk, flash);
    const before = chosen(&desk).account;
    try desk.click(accounts.at(0).at(1));
    try expect(!ids.eql(before, chosen(&desk).account));
    try desk.click(desks.tools.child("find").child("search"));
    try desk.write("Farm");
    try desk.draw();
    try expect(desk.rect(lines.at(1)).w > 0);
    try expect(desk.rect(lines.at(2)).w == 0);
    try desk.click(review.child("file").child("change"));
    try expect(state(&desk).read == null);
}

test "a total that doesn't add up is imported only when accepted" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.importing);
    try read(&desk, flash);
    const market = idOf(&desk, "Supermercado");
    for (chosen(&desk).choices) |*choice| choice.category = market;
    state(&desk).read.?.document.declared = .of(-100);
    try desk.draw();
    try desk.check("importing_mismatch", canvas.surface());
    try desk.click(foot.child("import"));
    try expect(said(&desk).len > 0);
    try desk.click(total.child("accept"));
    try desk.click(foot.child("import"));
    try expect(state(&desk).done != null);
}

test "an invoice goes only into a card; with the card frozen no account fits" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.importing);
    try read(&desk, santander);
    try desk.draw();
    try desk.check("importing_invoice", canvas.surface());
    try equal(idOf(&desk, "Cartão BTG"), chosen(&desk).account);
    try desk.click(review.child("file").child("change"));
    _ = try actions.freezeAccount(&desk.application.book.?, desk.keep.allocator(), idOf(&desk, "Cartão BTG"), true);
    try read(&desk, santander);
    try expect(state(&desk).read.?.chosen == null);
    try expect(desk.rect(review.child("setup").child("account").child("none")).w > 0);
}

test "Enter in the path or in the password reads the file, and the password leaves the field" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.importing);
    try desk.click(file.child("password"));
    try desk.write("segredo");
    try desk.key(.enter);
    try equal(@as(usize, 0), state(&desk).password.slice().len);
    try expect(said(&desk).len > 0);
    try state(&desk).path.set(flash);
    try desk.click(file.child("chosen").child("path"));
    try desk.key(.enter);
    try expect(state(&desk).read != null);
}

test "an invoice into a card without its days gives the card the days of the invoice" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.importing);
    const card = ids.random(std.testing.io);
    const spec: @import("domain/ledger/chart_edit.zig").CreateSpec = .{ .id = card, .name = "Cartão Santander", .type = .credit, .parent = idOf(&desk, "Cartões de crédito") };
    try expect(try actions.createAccount(&desk.application.book.?, desk.keep.allocator(), spec) == null);
    try read(&desk, santander);
    try equal(card, chosen(&desk).account);
    const market = idOf(&desk, "Supermercado");
    for (chosen(&desk).choices) |*choice| choice.category = market;
    state(&desk).accept = true;
    try desk.draw();
    try desk.click(foot.child("import"));
    try expect(state(&desk).done != null);
    try expect(desk.application.book.?.ledger().chart.get(card).closing_day != null);
}

test "the file is chosen in the folders: one opens, up goes back, a file fills the path" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.importing);
    desk.application.downloads = .{ .io = std.testing.io, .path = "module/dracma/src/test" };
    try desk.click(file.child("chosen").child("choose"));
    const chooser = &desk.application.screens.importing.chooser;
    try expect(chooser.open and chooser.entries.len > 0);

    const uis = @import("infrastructure/ui/toolkit/ui.zig");
    const card = uis.Id.root.child("pick").child("card");
    const rows = card.child("entries");
    for (chooser.entries, 0..) |found, index| {
        if (!std.mem.eql(u8, found.name, "fixtures")) continue;
        try desk.click(rows.at(index));
        break;
    }
    try expect(std.mem.endsWith(u8, chooser.folder, "fixtures"));
    try desk.check("importing_pick", canvas.surface());
    try desk.click(card.child("actions").child("up"));
    try expect(std.mem.endsWith(u8, chooser.folder, "test"));
    try desk.click(card.child("actions").child("cancel"));
    try expect(!chooser.open);
    try desk.click(file.child("chosen").child("choose"));
    for (chooser.entries, 0..) |found, index| {
        if (!std.mem.eql(u8, found.name, "fixtures")) continue;
        try desk.click(rows.at(index));
        break;
    }
    var taken: ?usize = null;
    for (chooser.entries, 0..) |found, index| {
        if (taken == null and !found.folder) taken = index;
    }
    try desk.click(rows.at(taken.?));
    try expect(!chooser.open);
    try expect(std.mem.endsWith(u8, state(&desk).path.slice(), ".pdf"));

    try chooser.show(std.testing.io, "module/dracma/src/test/nothing");
    try expect(chooser.unreadable);
}
