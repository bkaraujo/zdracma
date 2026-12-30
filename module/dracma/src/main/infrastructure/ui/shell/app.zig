// imports: 24
//! The app the platform runs: it keeps the UI, the book and the screens' state, feeds the UI with the platform's
//! events, describes the screen on each frame and hands the clipboard's requests to the platform.
const std = @import("std");
const Allocator = std.mem.Allocator;

const i18n = @import("commons/i18n.zig");
const logger = @import("commons/logger.zig");
const time = @import("commons/time.zig");
const date = @import("domain/shared/date.zig");
const Id = @import("domain/shared/id.zig").Id;
const commands = @import("infrastructure/ui/gfx/commands.zig");
const platforms = @import("infrastructure/ui/platform/app.zig");
const events = @import("infrastructure/ui/platform/event.zig");
const gates = @import("infrastructure/ui/screens/access/gate.zig");
const preferences = @import("infrastructure/ui/screens/form/preferences.zig");
const screens = @import("infrastructure/ui/screens/screens.zig");
const books = @import("infrastructure/ui/shell/book.zig");
const calendars = @import("infrastructure/ui/shell/calendar.zig");
const runners = @import("infrastructure/ui/shell/runner.zig");
const shells = @import("infrastructure/ui/shell/shell.zig");
const inputs = @import("infrastructure/ui/toolkit/input.zig");
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.ui.shell";
/// A ledger read, or why it was not.
const Loaded = struct { id: Id, book: anyerror!books.Book };
/// A ledger being read, and which asking it is.
const Sought = struct { id: Id, turn: u32 };
/// The number of the last ledger asked to be read, on the thread of the window.
var turns: u32 = 0;

/// Reads a ledger off the thread of the window.
const Load = struct {
    app: *Application,
    library: books.Library,
    id: Id,
    /// Which asking this is: a ledger no longer wanted when it lands is closed.
    turn: u32,
    found: anyerror!books.Book = error.NotRead,

    pub fn work(self: *Load) void {
        self.found = self.library.open(self.id);
    }

    pub fn land(self: *Load) void {
        const sought = self.app.loading orelse return;
        if (sought.turn != self.turn) return;
        self.app.forgetLoaded();
        self.app.loaded = .{ .id = self.id, .book = self.found };
        // The app's from now on.
        self.found = error.NotRead;
    }

    pub fn deinit(self: *Load) void {
        var book = self.found catch return;
        book.close();
    }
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
    downloads: ?@import("infrastructure/persistence/export_file.zig").Folder = null,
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
    administration: ?*@import("infrastructure/ui/screens/admin/admin.zig").Administration = null,
    /// F5 asked of the server, which has a pause between two (client mode).
    reloading: @import("infrastructure/ui/screens/access/requests.zig").Asking,
    /// The screen last said open in the log, by its name: of the gate or of the shell.
    said_open: []const u8 = "",

    pub fn init(gpa: Allocator) Application {
        logger.trace(module_name, "application initializing", .{});
        return .{
            .ui = .init(gpa, &.{}),
            .shell = .init(gpa),
            .screens = .init(gpa),
            .preferences = .init(gpa),
            .account = .init(gpa),
            .reloading = .init(gpa),
        };
    }

    pub fn deinit(self: *Application) void {
        logger.trace(module_name, "application closing", .{});
        if (self.book) |*book| book.close();
        self.forgetLoaded();
        self.reloading.deinit();
        self.account.deinit();
        self.preferences.deinit();
        self.screens.deinit();
        self.shell.deinit();
        self.queue.deinit(self.ui.gpa);
        self.ui.deinit();
    }

    /// The theme chosen the last time, kept beside the settings. `scratch` is an arena.
    pub fn recall(self: *Application, scratch: Allocator) !void {
        const name = try self.preferences.keptTheme(scratch) orelse return;
        self.shell.choice = std.meta.stringToEnum(@TypeOf(self.shell.choice), name) orelse return;
    }

    /// The day the app opens on: the period starts in its month.
    pub fn start(self: *Application, today: date.Date) void {
        logger.trace(module_name, "application starting", .{});
        self.today = today;
        self.shell.period = date.monthOf(today);
    }

    /// The book of the device, or why the screens have none.
    pub fn adopt(self: *Application, opened: anyerror!books.Book) void {
        self.book = opened catch |err| {
            logger.warn(module_name, "book not opened: {t}", .{err});
            self.screens.missing = if (err == error.LedgerInUse) screens.in_use else screens.unopened;
            return;
        };
    }

    pub fn app(self: *Application) platforms.App {
        return .{ .context = self, .eventFn = onEvent, .drawFn = onDraw, .wakeFn = onWake };
    }

    /// Whether it asks for a frame. A move of the pointer that changes nothing on the screen is only kept: the next
    /// frame knows where the pointer is.
    fn onEvent(context: *anyopaque, event: events.Event, host: platforms.Host) anyerror!bool {
        const self: *Application = @ptrCast(@alignCast(context));
        self.host = host;
        if (event == .scroll and event.scroll.modifiers.control) return self.resize(event.scroll);
        self.carry.factor = self.preferences.settings.of(.SCROLL_FACTOR);

        const converts = @import("infrastructure/ui/shell/input.zig");
        const converted = converts.convert(&event, &self.carry) orelse return event == .configure or event == .redraw;
        try self.queue.push(self.ui.gpa, converted);
        return switch (converted) {
            .pointer => |at| !self.settled or uis.stirs(&self.ui, at),
            .leave => !self.settled or uis.stirs(&self.ui, null),
            else => true,
        };
    }

    /// Control and the wheel change the font of what is under the pointer: the side bar's, or the screens'. True when it
    /// changed.
    fn resize(self: *Application, wheel: events.Scroll) !bool {
        const side = self.ui.rectOf(shells.side_id) orelse commands.Rect.empty;
        return self.preferences.step(if (wheel.x < side.right()) .FONT_SIDE else .FONT_SCREENS, self.carry.grown(wheel));
    }

    /// The screen is described once for each part of what came (`Queue.take`), so what is typed after a key that moves
    /// the keyboard goes to where it went, and once more when the last of them acted: what the act changed (the theme, the screen, a dialog) is read
    /// before the part that took the act is reached, so its pass shows the state before it; the last, with no input
    /// left, shows it at once (else only the next event, a move of the pointer, would). So does a part that only now
    /// knows its size.
    fn onDraw(context: *anyopaque, scratch: Allocator, frame: platforms.Frame) anyerror![]const commands.Command {
        const self: *Application = @ptrCast(@alignCast(context));
        self.ui.fonts = frame.fonts;
        self.now = frame.now;
        if (self.calendar) |calendar| {
            self.today = calendar.today();
            self.turns = frame.now + calendar.left();
        }
        self.preferences.toasts.expire(frame.now);
        const watch: time.clock.Stopwatch = .start();
        const resized = self.preferences.settle(frame.now);
        const landed = self.drain() or resized;
        self.settled = !landed;
        var acted = false;
        var list: commands.List = .empty;
        while (true) {
            try self.queue.take(self.ui.gpa, &self.ui.input);
            acted = self.ui.input.acted();
            if (acted) self.settled = false;
            list = try self.pass(scratch, frame);
            try self.clipboard();
            if (self.queue.empty()) break;
        }
        if (acted or landed or self.ui.unmeasured) {
            list = try self.pass(scratch, frame);
            watch.trace(module_name, "act on screen {s} drawn", .{@tagName(self.shell.screen)});
        }
        // What the pass after an act opened (another screen) may have a part that only now knows its size.
        if (self.ui.unmeasured) list = try self.pass(scratch, frame);
        return list.finish();
    }

    /// The next frame of the notices (the line of their time moves, or one goes), or sooner that of what moves on the
    /// screen (a drawer coming in) or the turn of the day.
    fn onWake(context: *anyopaque) ?i64 {
        const self: *Application = @ptrCast(@alignCast(context));
        const notice = self.preferences.toasts.wake(self.now);
        const moving = self.screens.wake(self.shell.screen, self.now) orelse self.watching();
        const day = self.turn();
        const soonest = @min(notice orelse never, moving orelse never, day orelse never, self.preferences.save_at orelse never);
        return if (soonest == never) null else soonest;
    }

    const never = std.math.maxInt(i64);

    /// When the day of the device turns: now, when it already did (the clock of the frames stops while it sleeps).
    fn turn(self: *const Application) ?i64 {
        const calendar = self.calendar orelse return null;
        // Nothing drawn yet: the window may not be ready for a frame, and the first one comes with its size.
        if (self.turns == 0) return null;
        return if (std.meta.eql(calendar.today(), self.today)) self.turns else self.now;
    }

    /// Administração, shown in the mode, reads the health again in time.
    fn watching(self: *const Application) ?i64 {
        const shown = self.administering(self.shell.screen) orelse return null;
        return shown.administration.wake(self.now);
    }

    /// The screen Administração and the gate of the session it is shown to, both there.
    const Administering = struct {
        administration: *@import("infrastructure/ui/screens/admin/admin.zig").Administration,
        gate: *gates.Gate,
    };

    // coverage: off
    /// Administração on the screen, with its session: administered() leaves it for Início without both.
    fn administering(self: *const Application, screen: shells.Screen) ?Administering {
        if (screen != .admin) return null;
        const administration = self.administration orelse return null;
        const gate = self.gate orelse return null;
        return .{ .administration = administration, .gate = gate };
    }

    fn pass(self: *Application, scratch: Allocator, frame: platforms.Frame) !commands.List {
        var watch: time.clock.Stopwatch = .start();
        // Before the fonts are taken: the ones of the account show on this pass.
        if (self.gate) |gate| try self.account.follow(gate, &self.preferences, &self.shell.choice, self.here(scratch));
        const settings = &self.preferences.settings;
        self.shell.side_scale = themes.scaled(frame.scale, settings.of(.FONT_SIDE));
        try self.ui.begin(scratch, frame.area, themes.scaled(frame.scale, settings.of(.FONT_SCREENS)));
        const choice = self.shell.choice;
        try self.describe(scratch);
        try self.reload(scratch);
        if (self.shell.choice != choice) self.preferences.keepTheme(@tagName(self.shell.choice), self.now);
        const described = watch.lap();
        var list: commands.List = .empty;
        try self.ui.end(&list);
        watch.verbose(module_name, "pass at {d} ms: described in {d} us, laid out", .{ frame.now, described });
        return list;
    }

    /// F5. The server, where it is one that answers (client mode), says first whether its pause since the last one is
    /// over; until then what is shown stays, and a notice says how long to wait. After the frame is described, when what
    /// landed was already taken.
    fn reload(self: *Application, scratch: Allocator) !void {
        const pressed = self.ui.input.take(.f5, .{});
        const gate = self.gate orelse return if (pressed) self.again();
        // Nothing to read before Entrar, nor for who left meanwhile.
        if (!gate.signed()) return self.reloading.drop();
        const facade = gate.reader orelse gate.facade;
        if (facade.reload_fn == null) return if (pressed) self.again();
        if (pressed) try self.reloading.ask(gate.reads orelse gate.runner, facade, .{ .request = .reload });
        const answer = self.reloading.take() orelse return;
        const why = answer.result.written orelse return self.again();
        if (std.mem.eql(u8, why.key, gates.expired_key)) {
            gate.lists.expired = true;
            return;
        }
        self.preferences.toasts.push(try self.here(scratch).said(why), self.now);
    }

    /// Reads again what the window shows: the lists of access, the health in Administração, or the ledger, whose screens
    /// then ask their reports again.
    fn again(self: *Application) !void {
        if (self.gate) |gate| gate.reload();
        if (self.administering(self.shell.screen)) |shown| {
            shown.administration.asked = true;
            return;
        }
        if (self.book) |*book| try book.reload();
    }

    /// What the screens of access get on this frame.
    fn here(self: *Application, scratch: Allocator) gates.Here {
        const toasts = &self.preferences.toasts;
        return .{ .ui = &self.ui, .theme = &self.theme, .scratch = scratch, .catalog = self.catalog, .toasts = toasts, .now = self.now };
    }

    /// Before a ledger is open, the window is the gate's: no shell.
    fn gated(self: *Application, scratch: Allocator) !bool {
        const gate = self.gate orelse return false;
        if (gate.opened() and self.ready(gate)) return false;
        // Whichever way the session ended: Sair of the menu, of Escolher livro, or the server.
        if (!gate.signed()) if (self.administration) |administration| try administration.reset();
        self.theme = themes.of(self.shell.scheme()).*;
        const watch: time.clock.Stopwatch = .start();
        const phase = gate.phase;
        try gate.build(self.here(scratch));
        try self.preferences.toasts.describe(&self.ui, &self.theme, self.now);
        // On a ledger still being read there is no screen yet: the shell says its own.
        if (phase != .open) self.sayOpen(@tagName(phase), watch);
        // A ledger just opened: the shell starts on Início.
        if (gate.opened()) self.shell.screen = .home;
        return true;
    }

    /// The brand and Sair of the menu, for the session.
    fn session(self: *Application, scratch: Allocator) !void {
        const gate = self.gate orelse return;
        const asked = self.shell.asked orelse return;
        self.shell.asked = null;
        switch (asked) {
            .choose => gate.choose(),
            .sign_out => try gate.signOut(self.here(scratch)),
        }
    }

    /// Whether the book of the ledger chosen is there for the shell.
    // unwraps: 1
    fn ready(self: *const Application, gate: *const gates.Gate) bool {
        if (self.library == null) return true;
        // The gate is open on a ledger.
        const ledger = gate.ledger.?;
        const book = if (self.book) |*found| found else return false;
        return same(ledger.id, book.ledger().id);
    }

    // unwraps: 1
    /// The book is the ledger open at the gate: another one opened reads it, none closes it.
    /// None of what the screens keep passes from one ledger, or from one user, to the next. A session that ended on the
    /// server leaves for Entrar. A change on its way is waited for before its book is closed.
    fn follow(self: *Application, scratch: Allocator) !void {
        const gate = self.gate orelse return;
        const library = self.library orelse return;
        const administered_out = if (self.administration) |administration| administration.expired else false;
        const ended = gate.lists.expired or administered_out or (if (self.book) |*book| book.expired else false);
        if (ended) try gate.expire(self.here(scratch));
        const wanted: ?Id = if (gate.ledger) |ledger| ledger.id else null;
        const held: ?Id = if (self.book) |*book| book.ledger().id else null;
        if (self.loading) |sought| if (!same(wanted, sought.id)) self.unwanted();
        if (same(wanted, held)) return;
        if (self.book) |*book| if (book.writing()) return;
        self.screens.reset(library.gpa);
        self.shell.renew(date.monthOf(self.today));
        if (self.book) |*book| book.close();
        self.book = null;
        const id = wanted orelse return;
        const found = self.opening(library, id) orelse return;
        var book = found catch |err| return self.unopened(gate, scratch, err);
        book.runner = self.queues.write;
        book.local = self.queues.local;
        self.told = book.said;
        self.book = book;
        // Read on the runner, the ledger is told as open now that it is. There is one: `wanted` is its id.
        if (self.queues.write == null) return;

        const messages = @import("domain/shared/messages.zig");
        const name: []const u8 = gate.ledger.?.name.text();
        const opened = try messages.fill(scratch, "shell.opened", &.{.{ .name = "ledger", .value = .{ .text = name } }});
        self.here(scratch).tell("{s}", .{opened});
    }

    fn unopened(self: *Application, gate: *gates.Gate, scratch: Allocator, err: anyerror) !void {
        logger.warn(module_name, "ledger not opened: {t}", .{err});
        if (err == error.Expired) return gate.expire(self.here(scratch));
        gate.choose();
        self.preferences.toasts.push(books.unread, self.now);
    }

    /// The ledger `id`, read at once without a runner; with one, null until it is read.
    fn opening(self: *Application, library: books.Library, id: Id) ?(anyerror!books.Book) {
        const runner = self.queues.read orelse self.queues.write orelse return library.open(id);
        if (self.loaded) |loaded| if (same(loaded.id, id)) {
            self.loaded = null;
            self.loading = null;
            return loaded.book;
        };
        // The one wanted: `follow` gave up any other.
        if (self.loading != null) return null;
        turns +%= 1;
        runner.submit(Load, .{ .app = self, .library = library, .id = id, .turn = turns }) catch |err| return @as(anyerror!books.Book, err);
        self.loading = .{ .id = id, .turn = turns };
        return null;
    }

    /// Gives up the ledger being read: another one, or none, is wanted now.
    fn unwanted(self: *Application) void {
        self.loading = null;
        self.forgetLoaded();
    }

    /// Hands the answers of every queue to the app; true when there was one.
    fn drain(self: *Application) bool {
        var landed = false;
        for ([_]?*runners.Runner{ self.queues.write, self.queues.read, self.queues.local }) |found| {
            const runner = found orelse continue;
            if (runner.drain()) landed = true;
        }
        return landed;
    }

    /// Closes a ledger read that nobody took.
    fn forgetLoaded(self: *Application) void {
        const loaded = self.loaded orelse return;
        self.loaded = null;
        var book = loaded.book catch return;
        book.close();
    }

    fn describe(self: *Application, scratch: Allocator) !void {
        try self.follow(scratch);
        if (self.book) |*book| book.renew();
        if (try self.gated(scratch)) return;
        self.shell.signed = if (self.gate) |gate| try gate.brand(scratch) else null;
        self.administered();
        const watch: time.clock.Stopwatch = .start();
        self.theme = themes.of(self.shell.scheme()).*;
        const screen = self.shell.screen;
        self.screens.leave(screen);
        if (screen != .settings) self.preferences.tab = 0;
        const top = screens.top(screen);
        const closed = if (self.book) |*book| book.ledger().closed else null;
        const acted = try self.shell.begin(&self.ui, &self.theme, top, closed);
        var context = self.contextOf(scratch, acted, if (top.search) self.shell.search.slice() else "");
        const pointer = if (context) |*found| found else null;
        try self.content(scratch, screen, pointer);
        try shells.Shell.end(&self.ui);
        const theme = &self.theme;
        try self.screens.overlays(&self.ui, theme, screen, pointer);
        if (screen == .ledger) try self.ledgerOverlays(scratch);
        if (self.administering(screen)) |shown| try adminOverlays(shown, self.here(scratch));
        try self.session(scratch);
        self.tell();
        try self.tellRefused(scratch);
        try self.preferences.toasts.describe(&self.ui, &self.theme, self.now);
        self.screens.opened = screen;
        self.sayOpen(@tagName(screen), watch);
    }

    /// Says in the log that the screen `name` opened, in the time since `watch`: once, not at each pass. The web client
    /// says the same, by the same names, in the console of the browser (`app.js`).
    fn sayOpen(self: *Application, name: []const u8, watch: time.clock.Stopwatch) void {
        if (std.mem.eql(u8, self.said_open, name)) return;
        self.said_open = name;
        watch.debug(module_name, "screen {s} opened", .{name});
    }

    /// Administração only for an administrator of the session: another one leaves it for Início.
    fn administered(self: *Application) void {
        const gate = self.gate orelse return;
        self.shell.admin = self.administration != null and gate.admin;
        if (self.shell.screen == .admin and !self.shell.admin) self.shell.screen = .home;
    }

    fn ledgerOverlays(self: *Application, scratch: Allocator) !void {
        const gate = self.gate orelse return;
        const members = @import("infrastructure/ui/screens/access/members.zig");
        try members.overlays(gate, self.here(scratch));
    }

    fn adminOverlays(shown: Administering, at: gates.Here) !void {
        const admins = @import("infrastructure/ui/screens/admin/admin.zig");
        try admins.overlays(shown.administration, at, shown.gate.login.text());
    }

    fn content(self: *Application, scratch: Allocator, screen: shells.Screen, context: ?*screens.Context) !void {
        if (self.administering(screen)) |shown| {
            const admins = @import("infrastructure/ui/screens/admin/admin.zig");
            return admins.build(shown.administration, self.here(scratch));
        }
        if (screen == .ledger) {
            const gate = self.gate orelse return;
            const members = @import("infrastructure/ui/screens/access/members.zig");
            return members.build(gate, self.here(scratch));
        }
        if (screen != .settings) return self.screens.build(&self.ui, &self.theme, screen, context);
        return self.preferences.build(&self.ui, &self.theme, .{ .scratch = scratch, .catalog = self.catalog, .now = self.now });
    }

    /// What the book said on this frame shows as a notice.
    fn tell(self: *Application) void {
        const book = if (self.book) |*found| found else return;
        if (book.said == self.told) return;
        self.told = book.said;
        const text = book.notice.text();
        if (text.len > 0) self.preferences.toasts.push(text, self.now);
    }

    /// A change that was not kept and that no dialog waits for is told as a notice.
    fn tellRefused(self: *Application, scratch: Allocator) !void {
        const book = if (self.book) |*found| found else return;
        const answer = book.answer orelse return;
        book.answer = null;
        const refused = answer.refusal orelse return;
        self.preferences.toasts.push(try self.here(scratch).said(refused), self.now);
    }

    /// What the screens get on this frame; none without a book.
    fn contextOf(self: *Application, scratch: Allocator, acted: bool, search: []const u8) ?screens.Context {
        const book = if (self.book) |*found| found else return null;
        return .{
            .book = book,
            .scratch = scratch,
            .period = self.shell.period,
            .today = self.today,
            .now = self.now,
            .catalog = self.catalog,
            .reports = self.reported(),
            .notices = &self.preferences.toasts,
            .acted = acted,
            .timed = self.ui.input.acted() or self.screens.opened != self.shell.screen,
            .search = search,
            .planned = self.shell.planned,
            .tool = self.shell.tool,
            .downloads = self.downloads,
        };
    }

    /// Where the reports come from in the client mode, asked on the queue of the reads.
    fn reported(self: *const Application) ?@import("infrastructure/ui/screens/form/reported.zig").Source {
        const library = self.library orelse return null;
        const facade = library.reports orelse return null;
        return .{ .facade = facade, .runner = self.queues.read orelse self.queues.write };
    }

    fn clipboard(self: *Application) !void {
        const host = self.host orelse return;
        if (self.ui.clipboard.copy) |text| _ = try host.copy(text);
        if (self.ui.clipboard.paste) try host.paste();
    }
};

/// Whether both are none, or the same ledger.
fn same(a: ?Id, b: ?Id) bool {
    const left = a orelse return b == null;
    const right = b orelse return false;
    return std.mem.eql(u8, &left, &right);
}
