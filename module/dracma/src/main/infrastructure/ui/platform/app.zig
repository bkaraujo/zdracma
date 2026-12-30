//! What a platform runs, without knowing it: the app is handed to the platform's `main` as this interface. The
//! platform tells it what happened and asks it for a frame; the app reaches the system (the clipboard) through `Host`.
const std = @import("std");

const commands = @import("infrastructure/ui/gfx/commands.zig");
const fonts = @import("infrastructure/ui/gfx/font/font.zig");
const events = @import("infrastructure/ui/platform/event.zig");

/// What a frame is drawn in: the app's area of the window (physical pixels), the scale (1/120), the fonts the
/// platform draws with (`FontId` is the index) and the time, in milliseconds of the platform's clock (what goes away
/// on its own, a notice, counts from it).
pub const Frame = struct { area: commands.Rect, scale: u16, fonts: []const fonts.Font, now: i64 = 0 };

/// What the platform does for the app; handed to it with each event.
pub const Host = struct {
    context: *anyopaque,
    /// `text` becomes the clipboard's; false when the system has no clipboard.
    copyFn: *const fn (context: *anyopaque, text: []const u8) anyerror!bool,
    /// Asks for the clipboard's text: it comes as a `paste` event.
    pasteFn: *const fn (context: *anyopaque) anyerror!void,

    pub fn copy(self: Host, text: []const u8) !bool {
        return self.copyFn(self.context, text);
    }

    pub fn paste(self: Host) !void {
        return self.pasteFn(self.context);
    }
};

/// The app as the platform sees it; `context` is the app's own, given back to each function.
pub const App = struct {
    context: *anyopaque,
    /// True when the window must be drawn again.
    eventFn: *const fn (context: *anyopaque, event: events.Event, host: Host) anyerror!bool,
    /// The commands of a frame, in `scratch` (the frame's arena).
    drawFn: *const fn (context: *anyopaque, scratch: std.mem.Allocator, frame: Frame) anyerror![]const commands.Command,
    /// When the app wants a frame with no event (a notice to take off), in the time of `Frame.now`; null for never.
    wakeFn: ?*const fn (context: *anyopaque) ?i64 = null,
    /// Readable when an answer the app waits for arrived, so that a frame is drawn; -1 for none.
    woken: i32 = -1,

    pub fn event(self: App, value: events.Event, host: Host) !bool {
        return self.eventFn(self.context, value, host);
    }

    pub fn draw(self: App, scratch: std.mem.Allocator, frame: Frame) ![]const commands.Command {
        return self.drawFn(self.context, scratch, frame);
    }

    pub fn wake(self: App) ?i64 {
        const wakeFn = self.wakeFn orelse return null;
        return wakeFn(self.context);
    }
};
