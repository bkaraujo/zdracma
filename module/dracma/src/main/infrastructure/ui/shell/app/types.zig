// imports: 14
//! The types of `shell/app`. The functions are in `app.zig`, `load.zig`; a type names the ones that are its methods.
const std = @import("std");

const i18n = @import("commons/i18n.zig");
const calendars = @import("commons/time.zig").calendar;
const date = @import("commons/time.zig").date;
const Id = @import("domain/shared.zig").id.Id;
const platforms = @import("infrastructure/ui/platform.zig").app;
const screens = @import("infrastructure/ui/screens.zig");
const gates = @import("infrastructure/ui/screens.zig").gate;
const preferences = @import("infrastructure/ui/screens.zig").preferences;
const apps = @import("infrastructure/ui/shell/app/app.zig");
const load = @import("infrastructure/ui/shell/app/load.zig");
const books = @import("infrastructure/ui/shell/book.zig");
const runners = @import("infrastructure/ui/shell/runner.zig");
const shells = @import("infrastructure/ui/shell/shell.zig");
const inputs = @import("infrastructure/ui/toolkit.zig").input;
const themes = @import("infrastructure/ui/toolkit.zig").theme;
const uis = @import("infrastructure/ui/toolkit.zig").ui;

/// A ledger read, or why it was not.
const Loaded = struct { id: Id, book: anyerror!books.Book };

/// A ledger being read, and which asking it is.
const Sought = struct { id: Id, turn: u32 };

/// Reads a ledger off the thread of the window.
pub const Load = struct {
    app: *Application,
    library: books.Library,
    id: Id,
    /// Which asking this is: a ledger no longer wanted when it lands is closed.
    turn: u32,
    found: anyerror!books.Book = error.NotRead,

    pub const work = load.work;
    pub const land = load.land;
    pub const deinit = load.deinit;
};

// fields: 27
pub const Application = struct {
    ui: uis.Ui,
    /// What came since the last frame, in order: each pass takes a part of it.
    queue: inputs.Queue = .{},
    /// The last frame came of no act: what it shows is final, and a move of the pointer over the same part changes
    /// nothing.
    settled: bool = false,
    /// What the wheel moved short of a pixel.
    carry: @import("infrastructure/ui/shell/input.zig").Carry = .{},
    theme: themes.Theme = themes.light,
    shell: shells.Shell,
    screens: screens.Screens,
    /// The book on disk; null where there is no place for it.
    book: ?books.Book = null,
    today: date.Date = .{ .year = 2000, .month = 1, .day = 1 },
    /// The clock of this device: `today` follows it while the app is open; without it, `today` is the day of `start`.
    calendar: ?calendars.Calendar = null,
    /// When the day turns, in the time of `now`.
    turns: i64 = 0,
    /// The messages of the refusals (beside the binary); without them a refusal shows its key.
    catalog: ?i18n.Catalog = null,
    /// The system, as of the last event (the clipboard).
    host: ?platforms.Host = null,
    /// Where Exportar saves.
    downloads: ?@import("infrastructure/persistence.zig").export_file.Folder = null,
    /// Configuração, and the notices of what was done.
    preferences: preferences.Preferences,
    /// The preferences of the user of the session, kept with its account.
    account: @import("infrastructure/ui/shell/account.zig").Account,
    /// The time of the frame (`Frame.now`).
    now: i64 = 0,
    /// The notice of the book already told (`Book.said`).
    told: u64 = 0,
    /// The session of the standalone mode: Entrar and Escolher livro before the shell; none in the other modes.
    gate: ?*gates.Gate = null,
    /// Where the ledger chosen at the gate is read and written: the book follows the gate.
    library: ?books.Library = null,
    /// Where the calls that wait on the network or the database run; none, and they are made where they are asked.
    queues: runners.Queues = .{},
    /// The ledger being read, and what came of reading it.
    loading: ?Sought = null,
    loaded: ?Loaded = null,
    /// Administração, for an administrator of the session; none in the modes without one.
    administration: ?*@import("infrastructure/ui/screens.zig").admin.Administration = null,
    /// F5 asked of the server, which has a pause between two (client mode).
    reloading: @import("infrastructure/ui/screens.zig").requests.Asking,
    /// The screen last said open in the log, by its name: of the gate or of the shell.
    said_open: []const u8 = "",

    pub const never = std.math.maxInt(i64);

    /// The screen Administração and the gate of the session it is shown to, both there.
    pub const Administering = struct {
        administration: *@import("infrastructure/ui/screens.zig").admin.Administration,
        gate: *gates.Gate,
    };

    pub const init = apps.init;
    pub const deinit = apps.deinit;
    pub const recall = apps.recall;
    pub const start = apps.start;
    pub const adopt = apps.adopt;
    pub const app = apps.app;
    pub const resize = apps.resize;
    pub const turn = apps.turn;
    pub const watching = apps.watching;
    pub const pass = apps.pass;
    pub const reload = apps.reload;
    pub const follow = apps.follow;
    pub const drain = apps.drain;
    pub const forgetLoaded = apps.forgetLoaded;
    pub const describe = apps.describe;
    pub const tell = apps.tell;
    pub const clipboard = apps.clipboard;
};
