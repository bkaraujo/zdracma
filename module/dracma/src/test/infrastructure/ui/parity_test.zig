//! What the desktop does as the web does: the tools of Orçamento and of Evolução, the result of Evolução, the file
//! chooser of Importação, the theme kept, and the keyboard on a surface that shows.
const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const gpa = std.testing.allocator;
const io = std.testing.io;
const strings = std.testing.expectEqualStrings;

const uis = @import("infrastructure/ui/toolkit/ui.zig");
const desks = @import("support/desk.zig");
const Desk = desks.Desk;

const screen = desks.content.child("screen");
const confirm = uis.Id.root.child("write").child("card").child("actions");

/// The folder of a temporary directory, as a path from where the tests run.
fn folderOf(tmp: *const std.testing.TmpDir, buffer: []u8) ![]const u8 {
    return std.fmt.bufPrint(buffer, ".zig-cache/tmp/{s}", .{&tmp.sub_path});
}

fn planned(desk: *Desk, year: u16) usize {
    return desk.application.book.?.ledger().budgets.get(year).items.len;
}

test "Orçamento: Copiar realizado and Limpar ask first; Salvar says it is saved" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.budget);
    const had = planned(&desk, 2026);
    try desk.click(desks.tools.child("clear"));
    try desk.click(confirm.child("cancel"));
    try equal(had, planned(&desk, 2026));
    try desk.click(desks.tools.child("copy"));
    try desk.key(.escape);
    try equal(had, planned(&desk, 2026));
    try desk.click(desks.tools.child("clear"));
    try desk.click(confirm.child("save"));
    try equal(@as(usize, 0), planned(&desk, 2026));
    // The year after has this one to copy from.
    try desk.click(desks.tools.child("period").child("next"));
    try desk.click(desks.tools.child("copy"));
    try desk.click(confirm.child("save"));
    try expect(planned(&desk, 2027) > 0);
    const toasts = &desk.application.preferences.toasts;
    toasts.count = 0;
    try desk.click(desks.tools.child("save"));
    try strings("Orçamento salvo", toasts.text(toasts.count - 1));
}

test "Orçamento: what the store does not keep shows its reason" {
    var desk: Desk = undefined;

    const memory = @import("../../application/memory_ledgers.zig");
    var store: memory.MemoryLedgers = .{ .keeps = true };
    defer store.deinit();
    try desk.init(false);
    defer desk.deinit();

    const books = @import("infrastructure/ui/shell/book.zig");
    desk.application.book = try books.Book.attach(gpa, io, store.store(), @splat(9));
    try desk.example(.budget);
    store.fails = error.Denied;
    try desk.click(desks.tools.child("clear"));
    try desk.click(confirm.child("save"));
    try expect(desk.application.screens.budget.said.len > 0);
}

test "Evolução: planned or not, the result opens with no transactions, and Exportar writes the table" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.evolution);
    try expect(desk.application.shell.planned);
    try desk.click(desks.tools.child("planned").child("box"));
    try expect(!desk.application.shell.planned);

    // The result is the last row.
    const evolution = &desk.application.screens.evolution;
    evolution.memory = .{ .account = null, .column = 12 };
    try desk.draw();
    try expect(desk.rect(screen.child("detail")).w > 0);
    try expect(desk.rect(screen.child("detail").child("none")).w > 0);

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var buffer: [128]u8 = undefined;
    const toasts = &desk.application.preferences.toasts;
    // Without a folder of downloads, and with one that is a file, it says it could not.
    try desk.click(desks.tools.child("exporting"));
    try strings("Não foi possível salvar o arquivo", toasts.text(toasts.count - 1));
    desk.application.downloads = .{ .io = io, .path = "build.zig" };
    try desk.click(desks.tools.child("exporting"));
    try strings("Não foi possível salvar o arquivo", toasts.text(toasts.count - 1));
    desk.application.downloads = .{ .io = io, .path = try folderOf(&tmp, &buffer) };
    try desk.click(desks.tools.child("exporting"));
    try strings("Arquivo exportado", toasts.text(toasts.count - 1));
    const written = try tmp.dir.readFileAlloc(io, "evolucao-2026.csv", gpa, .limited(1 << 20));
    defer gpa.free(written);
    try expect(std.mem.startsWith(u8, written, "\u{FEFF}Grupo;"));
}

test "the CSV quotes what divides and turns formulas into text; the folder of downloads" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var buffer: [128]u8 = undefined;
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();

    const exports = @import("infrastructure/persistence/export_file.zig");
    const folder: exports.Folder = .{ .io = io, .path = try folderOf(&tmp, &buffer) };
    const rows = [_][]const []const u8{
        &.{ "=1+1", "a;b", "say \"no\"" },
        &.{ "-1.234,56", "-12,5", "-a,00", "-1,ab", "" },
    };
    try exports.save(a, folder, "x.csv", &rows);
    const written = try tmp.dir.readFileAlloc(io, "x.csv", a, .limited(1 << 10));
    try strings("\u{FEFF}'=1+1;\"a;b\";\"say \"\"no\"\"\"\n-1.234,56;'-12,5;'-a,00;'-1,ab;", written);
    // The name taken, the file there stays as it is.
    try exports.save(a, folder, "x.csv", rows[1..]);
    try exports.save(a, folder, "x.csv", rows[1..]);
    try strings(written, try tmp.dir.readFileAlloc(io, "x.csv", a, .limited(1 << 10)));
    const second = try tmp.dir.readFileAlloc(io, "x (1).csv", a, .limited(1 << 10));
    try strings("\u{FEFF}-1.234,56;'-12,5;'-a,00;'-1,ab;", second);
    try strings(second, try tmp.dir.readFileAlloc(io, "x (2).csv", a, .limited(1 << 10)));
    try std.testing.expectError(error.FileNotFound, exports.save(a, folder, "none/y.csv", &rows));

    try strings("/d", (try exports.path(a, "/d", "/h")).?);
    try strings("/h/Downloads", (try exports.path(a, "", "/h")).?);
    try strings("/h/Downloads", (try exports.path(a, null, "/h")).?);
    try equal(@as(?[]const u8, null), try exports.path(a, null, ""));
    try equal(@as(?[]const u8, null), try exports.path(a, null, null));
    try strings("/h/Downloads", exports.downloads(io, a, .{ .home = "/h" }).?.path);
    try strings("/d", exports.downloads(io, a, .{ .download = "/d", .home = "/h" }).?.path);
    try expect(exports.downloads(io, a, .{}) == null);
    try expect(exports.downloads(io, std.testing.failing_allocator, .{ .home = "/h" }) == null);

    // The one the desktop keeps.
    try tmp.dir.writeFile(io, .{ .sub_path = "user-dirs.dirs", .data = "# x\nXDG_DOWNLOAD_DIR=\"$HOME/Transferências\"\n" });
    try strings("/h/Transferências", exports.downloads(io, a, .{ .config = folder.path, .home = "/h" }).?.path);
    try strings("/d/e", (try exports.configured(a, "XDG_DOWNLOAD_DIR=\"/d/e\"", "/h")).?);
    try equal(@as(?[]const u8, null), try exports.configured(a, "XDG_DOWNLOAD_DIR=\"d\"\nXDG_DOWNLOAD_DIR=\"/d", "/h"));
}

test "the theme chosen is kept and comes back; what can't be read or understood changes nothing" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    const application = &desk.application;
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    // With no folder nothing is read nor written.
    try application.recall(a);
    application.preferences.keepTheme("dark", 0);
    try strings("Tema alterado", application.preferences.toasts.text(0));

    application.preferences.folder = .{ .io = io, .dir = tmp.dir };
    try application.recall(a);
    try equal(.system, application.shell.choice);
    try desk.draw();
    try desk.click(desks.side.child("footer").child("scheme").child("dark"));

    const stores = @import("infrastructure/persistence/settings_file.zig");
    try strings("dark", (try stores.loadTheme(io, tmp.dir, a)).?);
    application.shell.choice = .system;
    try application.recall(a);
    try equal(.dark, application.shell.choice);
    try stores.saveTheme(io, tmp.dir, "none");
    try application.recall(a);
    try equal(.dark, application.shell.choice);

    try tmp.dir.deleteFile(io, stores.theme_file);
    try tmp.dir.createDirPath(io, stores.theme_file);
    try expect(std.meta.isError(stores.loadTheme(io, tmp.dir, a)));
    application.preferences.keepTheme("light", 0);
    try strings("Não foi possível gravar a configuração.", application.preferences.toasts.text(application.preferences.toasts.count - 1));
}

test "the file chooser: a folder that is none, the root, Escape, a long path, many files" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.importing);
    const chooser = &desk.application.screens.importing.chooser;
    // Without a folder of downloads it opens where the app runs.
    try desk.click(screen.child("file").child("chosen").child("choose"));
    try strings(".", chooser.folder);
    try desk.key(.escape);
    try expect(!chooser.open);

    try chooser.show(io, "module/dracma/src/test/nothing");
    try desk.draw();
    try expect(desk.rect(uis.Id.root.child("pick").child("card").child("none")).w > 0);
    var bare = std.testing.tmpDir(.{});
    defer bare.cleanup();
    var path: [128]u8 = undefined;
    try chooser.show(io, try folderOf(&bare, &path));
    try desk.draw();
    try expect(desk.rect(uis.Id.root.child("pick").child("card").child("none")).w > 0);
    try chooser.show(io, "/");
    try desk.draw();
    try desk.click(uis.Id.root.child("pick").child("card").child("actions").child("up"));
    try strings("/", chooser.folder);

    const long: [std.fs.max_path_bytes + 1]u8 = @splat('a');
    try chooser.show(io, &long);
    try strings("/", chooser.folder);

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var name: [32]u8 = undefined;
    for (0..2001) |index| {
        try tmp.dir.writeFile(io, .{ .sub_path = try std.fmt.bufPrint(&name, "{d}.csv", .{index}), .data = "" });
    }
    var buffer: [128]u8 = undefined;
    try chooser.show(io, try folderOf(&tmp, &buffer));
    try equal(@as(usize, 2000), chooser.entries.len);

    var failing: std.testing.FailingAllocator = .init(gpa, .{ .fail_index = 1 });

    const picks = @import("infrastructure/ui/screens/dialog/file_pick.zig");
    var poor: picks.FilePick = .init(failing.allocator());
    defer poor.deinit();
    try std.testing.expectError(error.OutOfMemory, poor.show(io, try folderOf(&tmp, &buffer)));
}

test "a search shows an archived project; an unchecked line is not imported; a line refused says which" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.projects);
    const book = &desk.application.book.?;
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const projects = &book.ledger().projects;
    const first = projects.projects.values()[0];
    const title = try a.dupe(u8, first.name);

    const actions = @import("infrastructure/ui/shell/actions.zig");
    if (!projects.isArchived(first.id)) try expect(try actions.archiveProject(book, a, first.id, desk.application.today) == null);
    try desk.draw();
    try desk.application.screens.projects.filter.set(title);
    try desk.draw();
    try expect(desk.rect(screen.child("body").child("aside").child("shelf").child("projects").at(0)).w > 0);

    try desk.visit(.importing);
    const importing = &desk.application.screens.importing;
    try importing.path.set("module/dracma/src/test/fixtures/flash-statement-2026-10.csv");
    try desk.click(screen.child("file").child("read"));
    const chart = &book.ledger().chart;
    var market: ?[16]u8 = null;
    for (chart.accounts.values()) |account| {
        if (std.mem.eql(u8, account.name, "Supermercado")) market = account.id;
    }
    const choices = importing.read.?.chosen.?.choices;
    for (choices) |*choice| choice.category = market;
    choices[0].include = false;
    // A list left open on a line the review no longer has is not shown.
    importing.edits.open = choices.len;
    try desk.draw();
    try expect(try actions.freezeAccount(book, a, market.?, true) == null);
    try desk.draw();
    try desk.click(screen.child("review").child("foot").child("import"));
    try expect(std.mem.startsWith(u8, importing.said.text(), "Linha 2: "));
}

test "Shift+Tab in a dialog that scrolls brings the part above back into sight" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.chart);
    desk.size = .{ 960, 260 };
    try desk.draw();
    try desk.click(desks.tools.child("action"));
    const form = uis.Id.root.child("account").child("card");
    const body = form.child("body");
    const ui = &desk.application.ui;
    try desk.click(form.child("name"));
    for (0..2) |_| try desk.key(.tab);
    while (ui.focus != form.child("name")) try desk.press(.tab, .{ .shift = true });
    const name = desk.rect(form.child("name"));
    try expect(name.y >= desk.rect(body).y);
}
