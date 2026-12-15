//! What a platform runs, without knowing it: the app is handed to the platform's `main` as this interface. The
//! platform tells it what happened and asks it for a frame; the app reaches the system (the clipboard) through `Host`.
const std = @import("std");
const commands = @import("gfx/commands.zig");
const fonts = @import("gfx/font/font.zig");
const events = @import("platform/event.zig");

/// What a frame is drawn in: the app's area of the window (physical pixels), the scale (1/120) and the fonts the
/// platform draws with (`FontId` is the index).
pub const Frame = struct { area: commands.Rect, scale: u16, fonts: []const fonts.Font };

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

pub const App = struct {
    context: *anyopaque,
    /// True when the window must be drawn again.
    eventFn: *const fn (context: *anyopaque, event: events.Event, host: Host) anyerror!bool,
    /// The commands of a frame, in `scratch` (the frame's arena).
    drawFn: *const fn (context: *anyopaque, scratch: std.mem.Allocator, frame: Frame) anyerror![]const commands.Command,

    pub fn event(self: App, value: events.Event, host: Host) !bool {
        return self.eventFn(self.context, value, host);
    }

    pub fn draw(self: App, scratch: std.mem.Allocator, frame: Frame) ![]const commands.Command {
        return self.drawFn(self.context, scratch, frame);
    }
};
