// imports: 13
//! The app the platform runs: it keeps the UI, the book and the screens' state, feeds the UI with the platform's
//! events, describes the screen on each frame and hands the clipboard's requests to the platform.
const std = @import("std");
const commands = @import("gfx/commands.zig");
const platforms = @import("platform/app.zig");
const events = @import("platform/event.zig");
const uis = @import("ui/ui.zig");
const themes = @import("ui/theme.zig");
const date = @import("domain/date.zig");
const inputs = @import("app/input.zig");
const galleries = @import("app/gallery.zig");
const shells = @import("app/shell.zig");
const screens = @import("app/screens/screens.zig");
const books = @import("app/book.zig");
const i18n = @import("commons/i18n.zig");
const Allocator = std.mem.Allocator;

// fields: 9
pub const Application = struct {
    ui: uis.Ui,
    theme: themes.Theme = themes.light,
    shell: shells.Shell,
    screens: screens.Screens,
    gallery: galleries.Gallery,
    /// The book on disk; null where there is no place for it.
    book: ?books.Book = null,
    today: date.Date = .{ .year = 2000, .month = 1, .day = 1 },
    /// The messages of the refusals (beside the binary); without them a refusal shows its key.
    catalog: ?i18n.Catalog = null,
    /// The system, as of the last event (the clipboard).
    host: ?platforms.Host = null,

    pub fn init(gpa: Allocator) Application {
        return .{ .ui = .init(gpa, &.{}), .shell = .init(gpa), .screens = .init(gpa), .gallery = .init(gpa) };
    }

    pub fn deinit(self: *Application) void {
        if (self.book) |*book| book.close();
        self.gallery.deinit();
        self.screens.deinit();
        self.shell.deinit();
        self.ui.deinit();
    }

    /// The day the app opens on: the period starts in its month.
    pub fn start(self: *Application, today: date.Date) void {
        self.today = today;
        self.shell.period = date.monthOf(today);
    }

    pub fn app(self: *Application) platforms.App {
        return .{ .context = self, .eventFn = onEvent, .drawFn = onDraw };
    }

    fn onEvent(context: *anyopaque, event: events.Event, host: platforms.Host) anyerror!bool {
        const self: *Application = @ptrCast(@alignCast(context));
        self.host = host;
        const converted = inputs.convert(&event) orelse return event == .configure or event == .redraw;
        try self.ui.feed(converted);
        return true;
    }

    /// A frame where the user acted is described twice: what the act changed (the theme, the screen, a dialog) is read
    /// before the part that took the act is reached, so the first pass shows the state before it; the second, with no
    /// input left, shows it at once (else only the next event, a move of the pointer, would).
    fn onDraw(context: *anyopaque, scratch: Allocator, frame: platforms.Frame) anyerror![]const commands.Command {
        const self: *Application = @ptrCast(@alignCast(context));
        self.ui.fonts = frame.fonts;
        const acted = self.ui.input.acted();
        var list = try self.pass(scratch, frame);
        try self.clipboard();
        if (acted) list = try self.pass(scratch, frame);
        return list.finish();
    }

    fn pass(self: *Application, scratch: Allocator, frame: platforms.Frame) !commands.List {
        try self.ui.begin(scratch, frame.area, frame.scale);
        try self.describe(scratch);
        var list: commands.List = .empty;
        try self.ui.end(&list);
        return list;
    }

    fn describe(self: *Application, scratch: Allocator) !void {
        self.theme = themes.of(self.shell.scheme).*;
        const screen = self.shell.screen;
        const top = screens.top(screen);
        const closed = if (self.book) |*book| book.ledger().closed else null;
        const acted = try self.shell.begin(&self.ui, &self.theme, top, closed);
        var context = self.contextOf(scratch, acted, if (top.search) self.shell.search.slice() else "");
        const pointer = if (context) |*found| found else null;
        if (screen == .gallery) try self.gallery.build(&self.ui, &self.theme) else try self.screens.build(&self.ui, &self.theme, screen, pointer);
        try shells.Shell.end(&self.ui);
        if (screen == .gallery) return self.gallery.overlays(&self.ui, &self.theme);
        try self.screens.overlays(&self.ui, &self.theme, screen, pointer);
    }

    /// What the screens get on this frame; none without a book.
    fn contextOf(self: *Application, scratch: Allocator, acted: bool, search: []const u8) ?screens.Context {
        const book = if (self.book) |*found| found else return null;
        return .{
            .book = book,
            .scratch = scratch,
            .period = self.shell.period,
            .today = self.today,
            .catalog = self.catalog,
            .acted = acted,
            .search = search,
        };
    }

    fn clipboard(self: *Application) !void {
        const host = self.host orelse return;
        if (self.ui.clipboard.copy) |text| _ = try host.copy(text);
        if (self.ui.clipboard.paste) try host.paste();
    }
};
