//! The app the platform runs: it keeps the UI and the screen's state, feeds the UI with the platform's events,
//! describes the screen on each frame and hands the clipboard's requests to the platform.
const std = @import("std");
const commands = @import("gfx/commands.zig");
const platforms = @import("platform/app.zig");
const events = @import("platform/event.zig");
const uis = @import("ui/ui.zig");
const themes = @import("ui/theme.zig");
const inputs = @import("app/input.zig");
const galleries = @import("app/gallery.zig");
const Allocator = std.mem.Allocator;

pub const Application = struct {
    ui: uis.Ui,
    theme: themes.Theme = themes.light,
    gallery: galleries.Gallery,
    /// The system, as of the last event (the clipboard).
    host: ?platforms.Host = null,

    pub fn init(gpa: Allocator) Application {
        return .{ .ui = .init(gpa, &.{}), .gallery = .init(gpa) };
    }

    pub fn deinit(self: *Application) void {
        self.gallery.deinit();
        self.ui.deinit();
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

    fn onDraw(context: *anyopaque, scratch: Allocator, frame: platforms.Frame) anyerror![]const commands.Command {
        const self: *Application = @ptrCast(@alignCast(context));
        self.ui.fonts = frame.fonts;
        try self.ui.begin(scratch, frame.area, frame.scale);
        self.theme = themes.of(self.gallery.scheme).*;
        try self.gallery.build(&self.ui, &self.theme);
        var list: commands.List = .empty;
        try self.ui.end(&list);
        try self.clipboard();
        return list.finish();
    }

    fn clipboard(self: *Application) !void {
        const host = self.host orelse return;
        if (self.ui.clipboard.copy) |text| _ = try host.copy(text);
        if (self.ui.clipboard.paste) try host.paste();
    }
};
