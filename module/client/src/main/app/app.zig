//! The app the platform runs: it keeps the UI and the screen's state, feeds the UI with the platform's events and
//! describes the screen on each frame. For now a sample of the UI's core (rows, columns, ids, focus and Tab): three
//! buttons that count their clicks.
const std = @import("std");
const commands = @import("gfx/commands.zig");
const platforms = @import("platform/app.zig");
const events = @import("platform/event.zig");
const uis = @import("ui/ui.zig");
const inputs = @import("app/input.zig");
const Allocator = std.mem.Allocator;
const Color = commands.Color;

const ink: Color = .{ .r = 36, .g = 36, .b = 40, .a = 255 };
const paper: Color = .{ .r = 250, .g = 250, .b = 252, .a = 255 };
const blue: Color = .{ .r = 40, .g = 110, .b = 200, .a = 255 };
const light: Color = .{ .r = 225, .g = 232, .b = 245, .a = 255 };
const white: Color = .{ .r = 255, .g = 255, .b = 255, .a = 255 };
const labels = [_][]const u8{ "Receitas", "Despesas", "Saldo" };

/// The row of buttons, parent of each button's id (its index).
pub const button_parent = uis.Id.root.child("screen").child("buttons");

pub const Application = struct {
    ui: uis.Ui,
    host: ?platforms.Host = null,
    clicks: [labels.len]u32 = .{ 0, 0, 0 },

    pub fn init(gpa: Allocator) Application {
        return .{ .ui = .init(gpa, &.{}) };
    }

    pub fn deinit(self: *Application) void {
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
        try self.build();
        var list: commands.List = .empty;
        try self.ui.end(&list);
        return list.finish();
    }

    fn build(self: *Application) !void {
        const ui = &self.ui;
        _ = try ui.open(.{ .name = "screen" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .padding = .all(ui.px(24)), .gap = ui.px(16) });
        try ui.paint(.{ .fill = .{ .color = paper } });
        const title = self.style(24);
        _ = try ui.leaf(.{ .name = "title" }, .{ .content = try ui.measure("dracma", title) });
        try ui.paint(.{ .text = .{ .text = "dracma", .style = title, .color = ink } });
        _ = try ui.open(.{ .name = "buttons" }, .{ .axis = .row, .gap = ui.px(8), .width = .{ .grow = 1 } });
        for (labels, 0..) |label, index| try self.button(index, label);
        try ui.close();
        try ui.close();
    }

    fn button(self: *Application, index: usize, label: []const u8) !void {
        const ui = &self.ui;
        var buffer: [64]u8 = undefined;
        const text = try std.fmt.bufPrint(&buffer, "{s} ({d})", .{ label, self.clicks[index] });
        const owned = try ui.scratch.dupe(u8, text);
        const padding = uis.Insets.symmetric(ui.px(16), ui.px(8));
        _ = try ui.leaf(.{ .index = index }, .{ .width = .{ .grow = 1 }, .padding = padding, .content = try ui.measure(owned, self.style(14)) });
        const state = try ui.interact(.{ .focusable = true });
        const activated = state.focused and (ui.input.take(.enter, .{}) or ui.input.take(.space, .{}));
        if (state.clicked or activated) self.clicks[index] += 1;
        const background = if (state.held) blue else if (state.hovered) light else white;
        try ui.paint(.{ .fill = .{ .color = background, .radius = @intCast(ui.px(6)) } });
        if (state.focused) try ui.paint(.{ .border = .{ .color = blue, .width = @intCast(ui.px(2)), .radius = @intCast(ui.px(6)) } });
        const color = if (state.held) white else ink;
        try ui.paint(.{ .text = .{ .text = owned, .style = self.style(14), .color = color, .alignment = .center } });
    }

    fn style(self: *const Application, size: u16) uis.Style {
        return .{ .font = @enumFromInt(0), .size = size * 64, .scale = self.ui.scale };
    }
};
