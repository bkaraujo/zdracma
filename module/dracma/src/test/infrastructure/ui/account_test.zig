//! The preferences kept with the account of the user: they come into use once it signs in, what it changes is sent, and
//! nothing of who left goes to who signs in next.
const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const gpa = std.testing.allocator;
const io = std.testing.io;
const strings = std.testing.expectEqualStrings;

const memory = @import("../../application/memory_access.zig");
const gates = @import("infrastructure/ui/screens/access/gate.zig");
const locals = @import("infrastructure/ui/screens/facade/local/local_access_facade.zig");
const runners = @import("infrastructure/ui/shell/runner.zig");
const desks = @import("support/desk.zig");
const Desk = desks.Desk;

const Setup = struct {
    desk: Desk,
    store: memory.MemoryAccess = .{},
    local: locals.LocalAccessFacade = undefined,
    gate: gates.Gate = undefined,
    runner: runners.Runner = .{ .gpa = gpa, .io = io },

    /// Before Entrar, over the folder of the desk.
    fn init(self: *Setup) !void {
        self.* = .{ .desk = undefined };
        try self.desk.init(true);
        try self.desk.example(.settings);
        self.local = .{ .use_case = .{ .directory = self.store.directory() } };
        self.gate = .init(gpa, self.local.facade());
        self.desk.application.gate = &self.gate;
        try self.desk.application.preferences.load(.{ .io = io, .dir = self.desk.tmp.dir }, self.desk.keep.allocator());
        try self.draw();
    }

    fn deinit(self: *Setup) void {
        self.runner.deinit();
        self.gate.deinit();
        self.desk.deinit();
    }

    fn draw(self: *Setup) !void {
        try self.desk.draw();
        try self.desk.draw();
    }

    /// Signed in, the shell on Configuração.
    fn enter(self: *Setup) !void {
        self.gate.phase = .open;
        self.gate.ledger = .{ .id = memory.casa, .role = .owner };
        self.desk.application.shell.screen = .settings;
        try self.draw();
    }

    fn land(self: *Setup) !void {
        while (self.runner.step()) {}
        try self.draw();
    }

    /// The wheel with Control over the content, up by one: the font of the screens.
    fn grow(self: *Setup) !void {
        const rect = self.desk.rect(desks.content);
        try self.desk.event(.{ .scroll = .{ .steps_y = -1, .x = rect.x + 5, .y = rect.y + 5, .modifiers = .{ .control = true } } });
    }

    fn notice(self: *Setup) []const u8 {
        const toasts = &self.desk.application.preferences.toasts;
        return if (toasts.count == 0) "" else toasts.text(toasts.count - 1);
    }
};

test "the preferences of the account take the place of the ones of the device, which keeps them too" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const application = &setup.desk.application;
    application.preferences.settings.values.set(.TOAST_LIMIT, 4);
    setup.store.prefer("THEME", "dark");
    setup.store.prefer("FONT_SCREENS", "18");
    try setup.enter();
    try equal(.dark, application.shell.choice);
    try equal(@as(u8, 18), application.preferences.settings.of(.FONT_SCREENS));
    try strings("18", application.preferences.display[2].slice());
    // What the account has not stays, and nothing was changed to be sent or told.
    try equal(@as(u8, 4), application.preferences.settings.of(.TOAST_LIMIT));
    try equal(@as(u32, 0), setup.store.writes);
    try strings("", setup.notice());
    const a = setup.desk.keep.allocator();

    const stores = @import("infrastructure/persistence/settings_file.zig");
    try equal(@as(?u8, 18), (try stores.load(io, setup.desk.tmp.dir, a)).values.get(.FONT_SCREENS));
    try strings("dark", (try stores.loadTheme(io, setup.desk.tmp.dir, a)).?);

    // A device that cannot keep its copy uses them all the same: the names of the files are taken by folders.
    for ([_][]const u8{ stores.file_name, stores.theme_file }) |name| {
        try setup.desk.tmp.dir.deleteFile(io, name);
        try setup.desk.tmp.dir.createDirPath(io, name);
        const inside = try setup.desk.tmp.dir.openDir(io, name, .{});
        defer inside.close(io);
        try inside.createDirPath(io, "inside");
    }
    try equal(.system, (try application.preferences.take(&.{ .{ .name = "THEME", .value = "system" }, .{ .name = "FONT_SIDE", .value = "11" } })).?);
    try equal(@as(u8, 11), application.preferences.settings.of(.FONT_SIDE));

    // Without a folder they are only used; a name of a newer version is not known here.
    try expect(try application.preferences.take(&.{ .{ .name = "LANGUAGE", .value = "pt" }, .{ .name = "TOAST_LIMIT", .value = "2" } }) == null);
    application.preferences.folder = null;
    try equal(.light, (try application.preferences.take(&.{.{ .name = "THEME", .value = "light" }})).?);
    try equal(@as(u8, 2), application.preferences.settings.of(.TOAST_LIMIT));
}

test "Salvar, the theme and the wheel are kept with the account; what fails is told" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    try setup.enter();
    const desk = &setup.desk;
    try desk.click(desks.content.child("notices").child("actions").child("save"));
    try setup.draw();
    try strings("3", setup.store.preference("DURATION_TOAST"));
    try strings("6", setup.store.preference("TOAST_POSITION"));
    try strings("3", setup.store.preference("TOAST_LIMIT"));
    try strings("", setup.store.preference("FONT_SIDE"));
    try desk.click(desks.content.child("display").child("actions").child("save"));
    try setup.draw();
    try strings("1", setup.store.preference("SCROLL_FACTOR"));
    try strings("14", setup.store.preference("FONT_SIDE"));
    try desk.click(desks.side.child("footer").child("scheme").child("dark"));
    try setup.draw();
    try strings("dark", setup.store.preference("THEME"));

    try setup.grow();
    try setup.draw();
    try strings("14", setup.store.preference("FONT_SCREENS"));
    try desk.wait(500);
    try setup.draw();
    try strings("15", setup.store.preference("FONT_SCREENS"));

    setup.store.fails = error.NoDatabase;
    try desk.click(desks.side.child("footer").child("scheme").child("light"));
    try setup.draw();
    try strings("Não foi possível acessar o banco de dados", setup.notice());
    try equal(.light, desk.application.shell.choice);
    setup.store.fails = error.Expired;
    try desk.click(desks.side.child("footer").child("scheme").child("dark"));
    try setup.draw();
    // The app goes back to Entrar by it, where the ledgers are the session's.
    try expect(setup.gate.lists.expired);
}

test "what is chosen while the account is read stays; who signs out leaves nothing for the next" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const application = &setup.desk.application;
    setup.gate.runner = &setup.runner;
    application.queues.write = &setup.runner;
    setup.store.prefer("THEME", "light");
    setup.store.prefer("FONT_SCREENS", "18");
    setup.store.prefer("FONT_SIDE", "12");
    // Before Entrar, the font is only of the device.
    try setup.grow();
    try setup.desk.wait(500);
    try setup.enter();
    try expect(application.account.loading.waiting);
    try setup.desk.click(desks.side.child("footer").child("scheme").child("dark"));
    try setup.grow();
    try setup.draw();
    try expect(application.account.keeping.waiting);
    try setup.land();
    try equal(.dark, application.shell.choice);
    try strings("dark", setup.store.preference("THEME"));
    try equal(@as(u8, 16), application.preferences.settings.of(.FONT_SCREENS));
    try equal(@as(u8, 12), application.preferences.settings.of(.FONT_SIDE));
    try setup.desk.wait(500);
    try setup.land();
    try strings("16", setup.store.preference("FONT_SCREENS"));
    try strings("12", setup.store.preference("FONT_SIDE"));

    setup.gate.phase = .sign_in;
    application.preferences.unsent.scheme = true;
    try setup.draw();
    try expect(!application.account.asked and !application.preferences.unsent.scheme and !application.preferences.chosen.scheme);
    // Read again on the next session; when it cannot be, the ones of the device go on.
    setup.store.fail_preferences = error.NoDatabase;
    try setup.enter();
    try setup.land();
    try equal(.dark, application.shell.choice);
    try expect(application.account.asked and !application.account.loading.waiting);
}
