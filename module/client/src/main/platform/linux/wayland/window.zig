//! A toplevel window on the compositor, straight on the socket: the globals it needs, a surface with the `xdg-shell`
//! role, the compositor's configures and pings, the scale of the outputs it is on, and the pointer, only to drive the
//! frame of `decoration.zig` (move, resize, maximize, close). The application draws in `canvas` and calls `present`.
const std = @import("std");
const wire = @import("platform/linux/wayland/connection.zig");
const protocol = @import("platform/linux/wayland/protocol.zig");
const shm = @import("platform/linux/wayland/shm.zig");
const decoration = @import("platform/decoration.zig");

pub const Error = shm.Error || error{Unsupported};

const native = @import("builtin").cpu.arch.endian();

pub const default_size = [2]i32{ 960, 640 };
pub const app_id = "dracma";
/// Two presses on the title bar closer than this (ms) maximize or restore.
pub const double_click = 400;

/// The objects of the window, by what they are; 0 is one not there.
pub const Kind = enum { registry, sync, compositor, shm, wm_base, seat, pointer, surface, xdg_surface, toplevel, cursor_shape, cursor };

pub const max_outputs = 8;
pub const Output = struct { id: u32, name: u32, scale: u32 = 1, entered: bool = false };

/// Where the pointer is, in logical pixels, the part of the frame under it, and the serial of its entering.
pub const Pointer = struct { at: [2]i32 = .{ 0, 0 }, hover: decoration.Part = .content, title_press: ?u32 = null, serial: u32 = 0 };

/// The compositor's error, as `wl_display.error` gave it.
pub const Fault = struct { object: u32 = 0, code: u32 = 0, text: [128]u8 = undefined, len: usize = 0 };

/// A buffer to draw a frame in, of the window's size in physical pixels.
pub const Canvas = struct { pixels: []u32, width: u32, height: u32, index: usize };

pub const Window = struct {
    connection: wire.Connection,
    title: []const u8,
    next_id: u32 = 2,
    ids: std.EnumArray(Kind, u32) = .initFill(0),
    compositor_version: u32 = 0,
    outputs: [max_outputs]Output = undefined,
    output_count: usize = 0,
    preferred_scale: ?u32 = null,
    scale: u32 = 1,
    size: [2]i32 = default_size,
    pending: [2]i32 = .{ 0, 0 },
    maximized: bool = false,
    configured: bool = false,
    closed: bool = false,
    synced: bool = false,
    /// The frame on screen is out of date.
    dirty: bool = true,
    pointer: Pointer = .{},
    pool: shm.Pool = .none,
    fault: Fault = .{},

    /// A window on `connection`, which it owns from now on; nothing is sent yet.
    pub fn init(connection: wire.Connection, title: []const u8) Window {
        return .{ .connection = connection, .title = title };
    }

    /// Binds the globals the window needs; `Unsupported` when the compositor lacks one.
    pub fn bindGlobals(self: *Window) Error!void {
        try self.newObject(.registry, protocol.display_id, protocol.display.get_registry, .{});
        try self.roundtrip();
        if (self.id(.compositor) == 0 or self.id(.shm) == 0 or self.id(.wm_base) == 0) return error.Unsupported;
        try self.connection.flush();
    }

    /// Makes the toplevel and waits for its first configure.
    pub fn show(self: *Window) Error!void {
        try self.newObject(.surface, self.id(.compositor), protocol.compositor.create_surface, .{});
        try self.newObject(.xdg_surface, self.id(.wm_base), protocol.wm_base.get_xdg_surface, .{self.id(.surface)});
        try self.newObject(.toplevel, self.id(.xdg_surface), protocol.xdg_surface.get_toplevel, .{});
        const toplevel = self.id(.toplevel);
        try self.connection.request(toplevel, protocol.toplevel.set_title, .{self.title});
        try self.connection.request(toplevel, protocol.toplevel.set_app_id, .{@as([]const u8, app_id)});
        try self.connection.request(toplevel, protocol.toplevel.set_min_size, .{ decoration.min_size[0], decoration.min_size[1] });
        try self.connection.request(self.id(.surface), protocol.surface.commit, .{});
        while (!self.configured) try self.wait();
        try self.connection.flush();
    }

    /// Lets go of the buffers and of the connection.
    pub fn close(self: *Window) void {
        self.pool.unmap();
        self.connection.close();
    }

    pub fn id(self: *const Window, kind: Kind) u32 {
        return self.ids.get(kind);
    }

    /// A new object of `kind`, made by request `opcode` of `object`: its id goes first, then `args`.
    fn newObject(self: *Window, kind: Kind, object: u32, opcode: u16, args: anytype) Error!void {
        const new = shm.take(&self.next_id);
        self.ids.set(kind, new);
        try self.connection.request(object, opcode, .{new} ++ args);
    }

    /// Waits until the compositor has handled every request sent so far.
    pub fn roundtrip(self: *Window) Error!void {
        self.synced = false;
        try self.newObject(.sync, protocol.display_id, protocol.display.sync, .{});
        while (!self.synced) try self.wait();
    }

    /// Sends what is queued, then waits for events and handles them.
    pub fn wait(self: *Window) Error!void {
        try self.connection.flush();
        try self.connection.read();
        while (try self.connection.next()) |message| try self.handle(message);
    }

    fn handle(self: *Window, message: wire.Message) Error!void {
        if (message.object == protocol.display_id) return self.onDisplay(message);
        if (self.kindOf(message.object)) |kind| return self.onObject(kind, message);
        if (self.outputOf(message.object)) |output| return self.onOutput(output, message);
        // A buffer has only `release`; one of a pool already destroyed is gone.
        _ = self.pool.release(message.object);
    }

    fn kindOf(self: *const Window, object: u32) ?Kind {
        for (std.enums.values(Kind)) |kind| {
            if (self.id(kind) == object) return kind;
        }
        return null;
    }

    fn onObject(self: *Window, kind: Kind, message: wire.Message) Error!void {
        var args = message.args();
        switch (kind) {
            .registry => try self.onRegistry(message.opcode, &args),
            .sync => self.synced = true,
            .wm_base => try self.connection.request(self.id(.wm_base), protocol.wm_base.pong, .{try args.uint()}),
            .xdg_surface => try self.onConfigure(try args.uint()),
            .toplevel => try self.onToplevel(message.opcode, &args),
            .surface => try self.onSurface(message.opcode, &args),
            .seat => try self.onSeat(try args.uint()),
            .pointer => try self.onPointer(message.opcode, &args),
            .compositor, .shm, .cursor_shape, .cursor => {},
        }
    }

    fn onDisplay(self: *Window, message: wire.Message) Error!void {
        if (message.opcode != protocol.display.error_event) return;
        var args = message.args();
        self.fault.object = try args.uint();
        self.fault.code = try args.uint();
        const text = try args.string();
        self.fault.len = @min(text.len, self.fault.text.len);
        @memcpy(self.fault.text[0..self.fault.len], text[0..self.fault.len]);
        return error.Protocol;
    }

    fn onRegistry(self: *Window, opcode: u16, args: *wire.Args) Error!void {
        const name = try args.uint();
        if (opcode == protocol.registry.global_remove) return self.removeOutput(name);
        const interface = try args.string();
        const version = try args.uint();
        if (eql(interface, "wl_compositor") and version >= 4) {
            self.compositor_version = @min(version, 6);
            return self.bind(.compositor, name, interface, self.compositor_version);
        }
        if (eql(interface, "wl_shm")) return self.bind(.shm, name, interface, 1);
        if (eql(interface, "xdg_wm_base")) return self.bind(.wm_base, name, interface, 1);
        if (eql(interface, "wl_seat") and self.id(.seat) == 0) return self.bind(.seat, name, interface, 1);
        if (eql(interface, "wl_output")) return self.addOutput(name, @min(version, 2));
        if (eql(interface, protocol.cursor_shape.interface)) return self.bind(.cursor_shape, name, interface, 1);
    }

    /// `wl_registry.bind` has its new id last, after the interface and version it is for.
    fn bind(self: *Window, kind: Kind, name: u32, interface: []const u8, version: u32) Error!void {
        const new = shm.take(&self.next_id);
        self.ids.set(kind, new);
        try self.connection.request(self.id(.registry), protocol.registry.bind, .{ name, interface, version, new });
    }

    fn addOutput(self: *Window, name: u32, version: u32) Error!void {
        if (self.output_count == max_outputs) return;
        const new = shm.take(&self.next_id);
        self.outputs[self.output_count] = .{ .id = new, .name = name };
        self.output_count += 1;
        try self.connection.request(self.id(.registry), protocol.registry.bind, .{ name, @as([]const u8, "wl_output"), version, new });
    }

    fn removeOutput(self: *Window, name: u32) void {
        for (self.outputs[0..self.output_count], 0..) |output, n| {
            if (output.name != name) continue;
            self.output_count -= 1;
            self.outputs[n] = self.outputs[self.output_count];
            return self.updateScale();
        }
    }

    fn outputOf(self: *Window, object: u32) ?*Output {
        for (self.outputs[0..self.output_count]) |*output| {
            if (output.id == object) return output;
        }
        return null;
    }

    fn onOutput(self: *Window, output: *Output, message: wire.Message) Error!void {
        if (message.opcode != protocol.output.scale) return;
        var args = message.args();
        output.scale = @max(1, try args.uint());
        self.updateScale();
    }

    fn onSurface(self: *Window, opcode: u16, args: *wire.Args) Error!void {
        const value = try args.uint();
        if (opcode == protocol.surface.preferred_buffer_scale) {
            self.preferred_scale = @max(1, value);
        } else if (self.outputOf(value)) |output| {
            output.entered = opcode == protocol.surface.enter;
        }
        self.updateScale();
    }

    /// The compositor's preferred scale, or the largest of the outputs the window is on.
    fn updateScale(self: *Window) void {
        var scale: u32 = 1;
        for (self.outputs[0..self.output_count]) |output| {
            if (output.entered) scale = @max(scale, output.scale);
        }
        scale = self.preferred_scale orelse scale;
        if (scale == self.scale) return;
        self.scale = scale;
        self.dirty = true;
    }

    fn onConfigure(self: *Window, serial: u32) Error!void {
        try self.connection.request(self.id(.xdg_surface), protocol.xdg_surface.ack_configure, .{serial});
        for (0..2) |axis| {
            if (self.pending[axis] > 0) self.size[axis] = @max(self.pending[axis], decoration.min_size[axis]);
        }
        self.configured = true;
        self.dirty = true;
    }

    fn onToplevel(self: *Window, opcode: u16, args: *wire.Args) Error!void {
        if (opcode == protocol.toplevel.close) {
            self.closed = true;
            return;
        }
        if (opcode != protocol.toplevel.configure) return;
        self.pending = .{ try args.int(), try args.int() };
        const states = try args.array();
        self.maximized = false;
        for (0..states.len / 4) |n| {
            const state = std.mem.readInt(u32, states[4 * n ..][0..4], native);
            if (state == protocol.toplevel.state_maximized or state == protocol.toplevel.state_fullscreen) self.maximized = true;
        }
    }

    fn onSeat(self: *Window, capabilities: u32) Error!void {
        if (capabilities & protocol.seat.has_pointer == 0 or self.id(.pointer) != 0) return;
        try self.newObject(.pointer, self.id(.seat), protocol.seat.get_pointer, .{});
        if (self.id(.cursor_shape) == 0) return;
        try self.newObject(.cursor, self.id(.cursor_shape), protocol.cursor_shape.get_pointer, .{self.id(.pointer)});
    }

    fn onPointer(self: *Window, opcode: u16, args: *wire.Args) Error!void {
        switch (opcode) {
            protocol.pointer.enter => {
                self.pointer.serial = try args.uint();
                _ = try args.uint();
                try self.hover(args, true);
            },
            protocol.pointer.leave => self.setHover(.content),
            protocol.pointer.motion => {
                _ = try args.uint();
                try self.hover(args, false);
            },
            protocol.pointer.button => try self.onButton(args),
            else => {},
        }
    }

    /// The pointer at the two 24.8 coordinates next in `args`; its cursor follows the part under it.
    fn hover(self: *Window, args: *wire.Args, entered: bool) Error!void {
        self.pointer.at = .{ @divFloor(try args.int(), 256), @divFloor(try args.int(), 256) };
        const part = decoration.hit(self.size, self.pointer.at, self.maximized);
        const changed = !part.eql(self.pointer.hover);
        self.setHover(part);
        if (changed or entered) try self.setCursor();
    }

    fn setHover(self: *Window, part: decoration.Part) void {
        if (part.eql(self.pointer.hover)) return;
        if (part.eql(.close) or self.pointer.hover.eql(.close)) self.dirty = true;
        self.pointer.hover = part;
    }

    fn setCursor(self: *Window) Error!void {
        const cursor = self.id(.cursor);
        if (cursor == 0) return;
        try self.connection.request(cursor, protocol.cursor_shape.set_shape, .{ self.pointer.serial, shapeOf(self.pointer.hover) });
    }

    fn onButton(self: *Window, args: *wire.Args) Error!void {
        const serial = try args.uint();
        const time = try args.uint();
        if (try args.uint() != protocol.pointer.left_button or try args.uint() != 1) return;
        switch (decoration.hit(self.size, self.pointer.at, self.maximized)) {
            .content => {},
            .close => self.closed = true,
            .title => try self.onTitle(serial, time),
            .edge => |edge| {
                const grab = .{ self.id(.seat), serial, @intFromEnum(edge) };
                try self.connection.request(self.id(.toplevel), protocol.toplevel.resize, grab);
            },
        }
    }

    /// A press on the title bar moves the window; a second one soon after maximizes or restores it.
    fn onTitle(self: *Window, serial: u32, time: u32) Error!void {
        const toplevel = self.id(.toplevel);
        if (self.pointer.title_press) |before| {
            if (time -% before < double_click) {
                self.pointer.title_press = null;
                const opcode: u16 = if (self.maximized) protocol.toplevel.unset_maximized else protocol.toplevel.set_maximized;
                return self.connection.request(toplevel, opcode, .{});
            }
        }
        self.pointer.title_press = time;
        try self.connection.request(toplevel, protocol.toplevel.move, .{ self.id(.seat), serial });
    }

    /// A buffer to draw the next frame in, when the frame is out of date and the compositor is not reading both.
    pub fn canvas(self: *Window) Error!?Canvas {
        if (!self.dirty) return null;
        const width: u32 = @intCast(self.size[0] * @as(i32, @intCast(self.scale)));
        const height: u32 = @intCast(self.size[1] * @as(i32, @intCast(self.scale)));
        if (self.pool.width != width or self.pool.height != height) {
            try self.pool.destroy(&self.connection);
            self.pool = try .init(&self.connection, &self.next_id, self.id(.shm), width, height);
        }
        const index = self.pool.free() orelse return null;
        return .{ .pixels = self.pool.pixels(index), .width = width, .height = height, .index = index };
    }

    /// Shows the frame drawn in `drawn` and sends it.
    pub fn present(self: *Window, drawn: Canvas) Error!void {
        const buffer = &self.pool.buffers[drawn.index];
        const surface = self.id(.surface);
        try self.connection.request(surface, protocol.surface.attach, .{ buffer.id, @as(i32, 0), @as(i32, 0) });
        try self.connection.request(surface, protocol.surface.set_buffer_scale, .{@as(i32, @intCast(self.scale))});
        const size = .{ @as(i32, @intCast(drawn.width)), @as(i32, @intCast(drawn.height)) };
        try self.connection.request(surface, protocol.surface.damage_buffer, .{ @as(i32, 0), @as(i32, 0), size[0], size[1] });
        try self.connection.request(surface, protocol.surface.commit, .{});
        try self.connection.flush();
        buffer.busy = true;
        self.dirty = false;
    }
};

/// The system cursor over a part: the arrow, or the one that resizes that edge.
fn shapeOf(part: decoration.Part) u32 {
    const edge = switch (part) {
        .edge => |edge| edge,
        else => return protocol.cursor_shape.default,
    };
    return switch (edge) {
        .top => protocol.cursor_shape.n_resize,
        .bottom => protocol.cursor_shape.s_resize,
        .left => protocol.cursor_shape.w_resize,
        .right => protocol.cursor_shape.e_resize,
        .top_left => protocol.cursor_shape.nw_resize,
        .top_right => protocol.cursor_shape.ne_resize,
        .bottom_left => protocol.cursor_shape.sw_resize,
        .bottom_right => protocol.cursor_shape.se_resize,
    };
}

fn eql(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}
