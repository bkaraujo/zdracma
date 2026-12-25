// imports: 21
//! The client mode of `dracma`: the entry point of the platform being compiled.
const std = @import("std");
const builtin = @import("builtin");

const messages = @import("infrastructure/config/message_files.zig");
const ChartFacade = @import("infrastructure/ui/screens/facade/chart_facade.zig").ChartFacade;
const EntryFacade = @import("infrastructure/ui/screens/facade/entry_facade.zig").EntryFacade;
const preferences = @import("infrastructure/ui/screens/form/preferences.zig");
const books = @import("infrastructure/ui/shell/book.zig");
const homes = @import("infrastructure/ui/shell/home.zig");

const platform = switch (builtin.os.tag) {
    .linux => if (builtin.abi.isAndroid())
        @import("infrastructure/ui/platform/android/main.zig")
    else
        @import("infrastructure/ui/platform/linux/main.zig"),
    .windows => @import("infrastructure/ui/platform/windows/main.zig"),
    else => @compileError("unsupported platform"),
};

/// Whether the system prefers dark, where the platform can tell.
const appearance = if (builtin.os.tag == .linux and !builtin.abi.isAndroid()) @import("infrastructure/ui/platform/linux/appearance.zig") else struct {
    pub fn prefersDark(_: ?[]const u8, _: ?[]const u8) ?bool {
        return null;
    }
};

/// The app lives as long as the platform's loop.
// coverage: off
pub fn run(init: std.process.Init) void {
    runWith(init, .{});
}

/// The facades of the mode. With `chart`, the Plano de contas shows and writes the chart that facade keeps (the
/// database of `standalone`); with `entries` too, the Extrato and Lançar show and write its transactions, read only when
/// one of them is opened; the Plano de contas never needs them. With `access`, the window opens on Entrar, and the
/// shell only once a ledger is chosen; with `ledgers` too, the book is that ledger, read and written there, and the
/// book of this device is not opened.
pub const Facades = struct {
    chart: ?ChartFacade = null,
    entries: ?EntryFacade = null,
    access: ?@import("application/ports/access_facade.zig").AccessFacade = null,
    ledgers: ?@import("application/ports/ledger_store.zig").LedgerStore = null,
    /// The server of the client mode, as Entrar names it when it cannot be reached.
    server: []const u8 = "",
    /// Administração, with `access`: for an administrator of the session.
    admin: ?@import("application/ports/admin_facade.zig").AdminFacade = null,
    /// Whose health Administração shows, as its dialog names it.
    admin_target: []const u8 = @import("domain/shared/messages.zig").text("app.admin.target.server"),
    /// With `access` and `ledgers`: the same over a connection that only reads, so that no read waits for a change.
    reading: ?Reading = null,
    /// With `ledgers`: the reports computed where the ledgers are kept (client mode), asked over the connection that
    /// reads.
    reports: ?@import("application/ports/report_facade.zig").ReportFacade = null,
};

/// What is only read, over a connection of its own.
pub const Reading = struct {
    access: @import("application/ports/access_facade.zig").AccessFacade,
    ledgers: @import("application/ports/ledger_store.zig").LedgerStore,
    /// The health of Administração, where reading it apart is safe.
    admin: ?@import("application/ports/admin_facade.zig").AdminFacade = null,
};

// coverage: off
pub fn runWith(init: std.process.Init, facades: Facades) void {
    const applications = @import("infrastructure/ui/shell/app.zig");
    var application: applications.Application = .init(init.gpa);
    defer application.deinit();

    const zones = @import("commons/zone.zig");
    const calendars = @import("infrastructure/ui/shell/calendar.zig");
    const calendar: calendars.Calendar = .{ .io = init.io, .zone = zones.load(init.io, init.arena.allocator(), .{
        .name = init.environ_map.get("TZ"),
        .folder = init.environ_map.get("TZDIR"),
    }) };
    application.calendar = calendar;
    application.start(calendar.today());
    if (facades.chart) |facade| application.mirror = .{ .gpa = init.gpa, .facade = facade, .entries = facades.entries };
    const gates = @import("infrastructure/ui/screens/access/gate.zig");
    var gate: ?gates.Gate = if (facades.access) |facade| .unasked(init.gpa, facade) else null;
    defer if (gate) |*found| found.deinit();
    if (gate) |*found| {
        found.server = facades.server;
        application.gate = found;
    }
    const admins = @import("infrastructure/ui/screens/admin/admin.zig");
    var administration: ?admins.Administration = if (facades.admin) |facade| .init(init.gpa, facade) else null;
    defer if (administration) |*found| found.deinit();
    if (administration) |*found| {
        found.target = facades.admin_target;
        application.administration = found;
    }
    const dark = appearance.prefersDark(init.environ_map.get("DBUS_SESSION_BUS_ADDRESS"), init.environ_map.get("XDG_RUNTIME_DIR"));
    application.shell.system = if (dark orelse false) .dark else .light;
    const placed = place(init);
    const folder: ?preferences.Folder = placed catch null;
    if (facades.ledgers) |store| application.library = .{ .gpa = init.gpa, .io = init.io, .store = store, .reports = facades.reports };
    readApart(facades.reading, &application);
    // The standalone mode reads the ledger chosen; the others, the book of this device.
    if (facades.ledgers == null) application.adopt(if (placed) |found| open(init, found) else |err| err);
    application.preferences.load(folder, init.arena.allocator()) catch {};
    application.catalog = messages.load(init.arena.allocator(), init.io, init.environ_map.get("DRACMA_CONFIG")) catch null;

    const backgrounds = @import("infrastructure/ui/shell/background.zig");
    // What waits on the network or the database runs off the thread of the window, so that it never freezes.
    var background: backgrounds.Background = .{};
    defer background.stop();
    deferTo(background.start(init, facades.reading != null), &application);
    // Asked once the gate is where it stays, and off the thread of the window where there is one.
    if (application.gate) |found| found.probe() catch {};
    var app = application.app();
    app.woken = background.event;
    platform.main(init, app);
}

/// The app, the gate and Administração ask what waits on the queues there are.
// coverage: off
fn deferTo(queues: anytype, application: anytype) void {
    application.queues = queues;
    if (application.gate) |gate| {
        gate.runner = queues.write;
        gate.reads = queues.read;
    }
    if (application.administration) |administration| {
        administration.lanes.write = queues.write;
        administration.lanes.reads = queues.read;
    }
    // The book of this device writes its journal there too; one of the database gets it when it is opened.
    if (application.book) |*book| {
        book.runner = queues.write;
        book.local = queues.local;
    }
}

/// Gives the gate, Administração and the library what only reads.
// coverage: off
fn readApart(found: ?Reading, application: anytype) void {
    const reading = found orelse return;
    if (application.gate) |gate| gate.reader = reading.access;
    if (application.administration) |administration| administration.lanes.reader = reading.admin;
    if (application.library) |*library| library.reads = reading.ledgers;
}

/// The folder of data of this device (made the first time).
// coverage: off
fn place(init: std.process.Init) !preferences.Folder {
    const arena = init.arena.allocator();
    const where = try homes.path(arena, init.environ_map.get("XDG_DATA_HOME"), init.environ_map.get("HOME")) orelse return error.NoHome;
    return .{ .io = init.io, .dir = try std.Io.Dir.cwd().createDirPathOpen(init.io, where, .{}) };
}

/// The book of this device, in its folder.
// coverage: off
fn open(init: std.process.Init, folder: preferences.Folder) !books.Book {
    const arena = init.arena.allocator();
    const home = try homes.load(init.io, folder.dir, arena);
    return try books.Book.open(init.gpa, init.io, folder.dir, arena, home.ledger, home.device);
}

// Compiles the catalog: a message missing in one language fails the build.
comptime {
    _ = messages.load;
}
