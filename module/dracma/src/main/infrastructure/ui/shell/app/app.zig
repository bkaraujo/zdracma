//! The functions of `shell/app`; the types name the ones that are their methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const logger = @import("commons/logger.zig");
const time = @import("commons/time.zig");
const date = @import("commons/time.zig").date;
const Id = @import("domain/shared.zig").id.Id;
const commands = @import("infrastructure/ui/gfx.zig").commands;
const events = @import("infrastructure/ui/platform.zig").event;
const platforms = @import("infrastructure/ui/platform.zig").app;
const screens = @import("infrastructure/ui/screens.zig");
const gates = @import("infrastructure/ui/screens.zig").gate;
const types = @import("infrastructure/ui/shell/app/types.zig");
const Application = types.Application;
const Load = types.Load;
const books = @import("infrastructure/ui/shell/book.zig");
const shells = @import("infrastructure/ui/shell/shell.zig");
const themes = @import("infrastructure/ui/toolkit.zig").theme;

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.ui.shell.app";

/// The number of the last ledger asked to be read, on the thread of the window.
var turns: u32 = 0;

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
    forgetLoaded(self);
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

    const uis = @import("infrastructure/ui/toolkit.zig").ui;
    return switch (converted) {
        .pointer => |at| !self.settled or uis.stirs(&self.ui, at),
        .leave => !self.settled or uis.stirs(&self.ui, null),
        else => true,
    };
}

/// Control and the wheel change the font of what is under the pointer: the side bar's, or the screens'. True when it
/// changed.
pub fn resize(self: *Application, wheel: events.Scroll) !bool {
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
    const never = Application.never;
    const soonest = @min(notice orelse never, moving orelse never, day orelse never, self.preferences.save_at orelse never);
    return if (soonest == Application.never) null else soonest;
}

/// When the day of the device turns: now, when it already did (the clock of the frames stops while it sleeps).
pub fn turn(self: *const Application) ?i64 {
    const calendar = self.calendar orelse return null;
    // Nothing drawn yet: the window may not be ready for a frame, and the first one comes with its size.
    if (self.turns == 0) return null;
    return if (std.meta.eql(calendar.today(), self.today)) self.turns else self.now;
}

/// Administração, shown in the mode, reads the health again in time.
pub fn watching(self: *const Application) ?i64 {
    const shown = administering(self, self.shell.screen) orelse return null;
    return shown.administration.wake(self.now);
}

// coverage: off
/// Administração on the screen, with its session: administered() leaves it for Início without both.
fn administering(self: *const Application, screen: shells.Screen) ?Application.Administering {
    if (screen != .admin) return null;
    const administration = self.administration orelse return null;
    const gate = self.gate orelse return null;
    return .{ .administration = administration, .gate = gate };
}

pub fn pass(self: *Application, scratch: Allocator, frame: platforms.Frame) !commands.List {
    var watch: time.clock.Stopwatch = .start();
    // Before the fonts are taken: the ones of the account show on this pass.
    if (self.gate) |gate| try self.account.follow(gate, &self.preferences, &self.shell.choice, here(self, scratch));
    const settings = &self.preferences.settings;
    self.shell.side_scale = themes.scaled(frame.scale, settings.of(.FONT_SIDE));
    try self.ui.begin(scratch, frame.area, themes.scaled(frame.scale, settings.of(.FONT_SCREENS)));
    const choice = self.shell.choice;
    try describe(self, scratch);
    try reload(self, scratch);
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
pub fn reload(self: *Application, scratch: Allocator) !void {
    const pressed = self.ui.input.take(.f5, .{});
    const gate = self.gate orelse return if (pressed) again(self);
    // Nothing to read before Entrar, nor for who left meanwhile.
    if (!gate.signed()) return self.reloading.drop();
    const facade = gate.reader orelse gate.facade;
    if (facade.reload_fn == null) return if (pressed) again(self);
    if (pressed) try self.reloading.ask(gate.reads orelse gate.runner, facade, .{ .request = .reload });
    const answer = self.reloading.take() orelse return;
    const why = answer.result.written orelse return again(self);
    if (std.mem.eql(u8, why.key, gates.expired_key)) {
        gate.lists.expired = true;
        return;
    }
    self.preferences.toasts.push(try here(self, scratch).said(why), self.now);
}

/// Reads again what the window shows: the lists of access, the health in Administração, or the ledger, whose screens
/// then ask their reports again.
fn again(self: *Application) !void {
    if (self.gate) |gate| gate.reload();
    if (administering(self, self.shell.screen)) |shown| {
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
    if (gate.opened() and ready(self, gate)) return false;
    // Whichever way the session ended: Sair of the menu, of Escolher livro, or the server.
    if (!gate.signed()) if (self.administration) |administration| try administration.reset();
    self.theme = themes.of(self.shell.scheme()).*;
    const watch: time.clock.Stopwatch = .start();
    const phase = gate.phase;
    try gate.build(here(self, scratch));
    try self.preferences.toasts.describe(&self.ui, &self.theme, self.now);
    // On a ledger still being read there is no screen yet: the shell says its own.
    if (phase != .open) sayOpen(self, @tagName(phase), watch);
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
        .sign_out => try gate.signOut(here(self, scratch)),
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
pub fn follow(self: *Application, scratch: Allocator) !void {
    const gate = self.gate orelse return;
    const library = self.library orelse return;
    const administered_out = if (self.administration) |administration| administration.expired else false;
    const ended = gate.lists.expired or administered_out or (if (self.book) |*book| book.expired else false);
    if (ended) try gate.expire(here(self, scratch));
    const wanted: ?Id = if (gate.ledger) |ledger| ledger.id else null;
    const held: ?Id = if (self.book) |*book| book.ledger().id else null;
    if (self.loading) |sought| if (!same(wanted, sought.id)) unwanted(self);
    if (same(wanted, held)) return;
    if (self.book) |*book| if (book.writing()) return;
    self.screens.reset(library.gpa);
    self.shell.renew(date.monthOf(self.today));
    if (self.book) |*book| book.close();
    self.book = null;
    const id = wanted orelse return;
    const found = opening(self, library, id) orelse return;
    var book = found catch |err| return unopened(self, gate, scratch, err);
    book.runner = self.queues.write;
    book.local = self.queues.local;
    self.told = book.said;
    self.book = book;
    // Read on the runner, the ledger is told as open now that it is. There is one: `wanted` is its id.
    if (self.queues.write == null) return;

    const messages = @import("domain/shared.zig").messages;
    const name: []const u8 = gate.ledger.?.name.text();
    const opened = try messages.fill(scratch, "shell.opened", &.{.{ .name = "ledger", .value = .{ .text = name } }});
    here(self, scratch).tell("{s}", .{opened});
}

fn unopened(self: *Application, gate: *gates.Gate, scratch: Allocator, err: anyerror) !void {
    logger.warn(module_name, "ledger not opened: {t}", .{err});
    if (err == error.Expired) return gate.expire(here(self, scratch));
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
    forgetLoaded(self);
}

/// Hands the answers of every queue to the app; true when there was one.
pub fn drain(self: *Application) bool {
    var landed = false;

    const runners = @import("infrastructure/ui/shell/runner.zig");
    for ([_]?*runners.Runner{ self.queues.write, self.queues.read, self.queues.local }) |found| {
        const runner = found orelse continue;
        if (runner.drain()) landed = true;
    }
    return landed;
}

/// Closes a ledger read that nobody took.
pub fn forgetLoaded(self: *Application) void {
    const loaded = self.loaded orelse return;
    self.loaded = null;
    var book = loaded.book catch return;
    book.close();
}

pub fn describe(self: *Application, scratch: Allocator) !void {
    try follow(self, scratch);
    if (self.book) |*book| book.renew();
    if (try gated(self, scratch)) return;
    self.shell.signed = if (self.gate) |gate| try gate.brand(scratch) else null;
    administered(self);
    const watch: time.clock.Stopwatch = .start();
    self.theme = themes.of(self.shell.scheme()).*;
    const screen = self.shell.screen;
    self.screens.leave(screen);
    if (screen != .settings) self.preferences.tab = 0;
    const top = screens.top(screen);
    const closed = if (self.book) |*book| book.ledger().closed else null;
    const acted = try self.shell.begin(&self.ui, &self.theme, top, closed);
    var context = contextOf(self, scratch, acted, if (top.search) self.shell.search.slice() else "");
    const pointer = if (context) |*found| found else null;
    try content(self, scratch, screen, pointer);
    try shells.Shell.end(&self.ui);
    const theme = &self.theme;
    try self.screens.overlays(&self.ui, theme, screen, pointer);
    if (screen == .ledger) try ledgerOverlays(self, scratch);
    if (administering(self, screen)) |shown| try adminOverlays(shown, here(self, scratch));
    try session(self, scratch);
    tell(self);
    try tellRefused(self, scratch);
    try self.preferences.toasts.describe(&self.ui, &self.theme, self.now);
    self.screens.opened = screen;
    sayOpen(self, @tagName(screen), watch);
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
    const members = @import("infrastructure/ui/screens.zig").members;
    try members.overlays(gate, here(self, scratch));
}

fn adminOverlays(shown: Application.Administering, at: gates.Here) !void {
    const admins = @import("infrastructure/ui/screens.zig").admin;
    try admins.overlays(shown.administration, at, shown.gate.login.text());
}

fn content(self: *Application, scratch: Allocator, screen: shells.Screen, context: ?*screens.Context) !void {
    if (administering(self, screen)) |shown| {
        const admins = @import("infrastructure/ui/screens.zig").admin;
        return admins.build(shown.administration, here(self, scratch));
    }
    if (screen == .ledger) {
        const gate = self.gate orelse return;
        const members = @import("infrastructure/ui/screens.zig").members;
        return members.build(gate, here(self, scratch));
    }
    if (screen != .settings) return self.screens.build(&self.ui, &self.theme, screen, context);
    return self.preferences.build(&self.ui, &self.theme, .{ .scratch = scratch, .catalog = self.catalog, .now = self.now });
}

/// What the book said on this frame shows as a notice.
pub fn tell(self: *Application) void {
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
    self.preferences.toasts.push(try here(self, scratch).said(refused), self.now);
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
        .reports = reported(self),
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
fn reported(self: *const Application) ?@import("infrastructure/ui/screens.zig").reported.Source {
    const library = self.library orelse return null;
    const facade = library.reports orelse return null;
    return .{ .facade = facade, .runner = self.queues.read orelse self.queues.write };
}

pub fn clipboard(self: *Application) !void {
    const host = self.host orelse return;
    if (self.ui.clipboard.copy) |text| _ = try host.copy(text);
    if (self.ui.clipboard.paste) try host.paste();
}

/// Whether both are none, or the same ledger.
fn same(a: ?Id, b: ?Id) bool {
    const left = a orelse return b == null;
    const right = b orelse return false;
    return std.mem.eql(u8, &left, &right);
}
