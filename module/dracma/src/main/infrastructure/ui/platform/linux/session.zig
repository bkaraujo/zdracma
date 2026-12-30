// imports: 13
//! The conversation with the Wayland compositor, with no socket: bytes in (`feed`), requests out (`outbox`), events for
//! the app (`pop`). It learns the globals, makes the window (surface, xdg-shell toplevel, decoration, scale), sizes it
//! by the monitor (`output.zig`), answers the compositor's pings, follows its size, state and scale, and moves, resizes,
//! maximizes or closes the window when the decoration it draws is clicked. The input is in `pointer.zig`, `keyboard.zig`
//! and `clipboard.zig`. What it never does is touch the system: the socket, the memory, the descriptors and the clock are the driver's (`System`).
const std = @import("std");
const Allocator = std.mem.Allocator;

const commands = @import("infrastructure/ui/gfx/commands.zig");
const events = @import("infrastructure/ui/platform/event.zig");
const buffers = @import("infrastructure/ui/platform/linux/buffers.zig");
const clipboards = @import("infrastructure/ui/platform/linux/clipboard.zig");
const cursors = @import("infrastructure/ui/platform/linux/cursor.zig");
const geometries = @import("infrastructure/ui/platform/linux/geometry.zig");
const keyboards = @import("infrastructure/ui/platform/linux/keyboard.zig");
const objects = @import("infrastructure/ui/platform/linux/objects.zig");
const outputs = @import("infrastructure/ui/platform/linux/output.zig");
const pointers = @import("infrastructure/ui/platform/linux/pointer.zig");
const protocol = @import("infrastructure/ui/platform/linux/protocol.zig");
const Interface = protocol.Interface;
const wire = @import("infrastructure/ui/platform/linux/wire.zig");

/// How the window presents itself to the compositor.
pub const Options = struct {
    /// Both live as long as the session.
    title: []const u8,
    app_id: []const u8,
};

/// What ends the session: the compositor broke the protocol or lacks a global, or the system gave no memory.
pub const Error = error{ ProtocolError, MissingGlobal, Malformed, Truncated, TooLong, ShmFailed, MissingFd } || Allocator.Error;

/// What the session asks of the system besides the memory of the buffers: descriptors, and the keyboard's layout
/// (null when the system has no libxkbcommon), and the images of the pointer when the compositor draws none.
pub const System = struct { files: clipboards.Files, keymap: ?keyboards.Keymap = null, cursors: ?cursors.Source = null };

/// The version of `wl_seat` bound, which the pointer's events depend on.
pub fn seatVersion(session: *const Session) u32 {
    const seat = session.globals.get(.seat) orelse return 0;
    return seat.version;
}

/// A global the registry announced: its name (a number) and the version it has.
const Global = struct { name: u32, version: u32, interface: []const u8 };

// fields: 21
pub const Session = struct {
    gpa: Allocator,
    options: Options,
    out: wire.Outbox,
    inbox: wire.Inbox,
    objects: objects.Objects,
    buffers: buffers.Buffers,
    queue: std.ArrayList(events.Event) = .empty,
    globals: std.EnumArray(Interface, ?Global) = .initFill(null),
    /// The singletons: the ids bound, and the ones of the window (0 is none).
    ids: std.EnumArray(Interface, u32) = .initFill(0),
    geometry: geometries.Geometry = .{},
    output: outputs.Output = .{},
    client_decoration: bool = true,
    /// The scale of `wl_surface.preferred_buffer_scale`, used when the compositor has no fractional scale.
    whole_scale: u16 = 1,
    system: System,
    pointer: pointers.Pointer = .{},
    keyboard: keyboards.Keyboard = .{},
    clipboard: clipboards.Clipboard = .{},
    /// The `serial` of the last key, click or focus: what taking the clipboard needs.
    input_serial: u32 = 0,
    /// A frame was asked for while the compositor held both buffers.
    starved: bool = false,
    /// What the compositor was last told of the surface's scale and size.
    told: struct { scale: u16 = 0, width: i32 = 0, height: i32 = 0 } = .{},
    /// The `wl_display.error` that ended it: the object and the code.
    failure: ?[2]u32 = null,

    pub fn init(gpa: Allocator, source: buffers.ShmSource, system: System, options: Options) Allocator.Error!Session {
        var o: objects.Objects = try .init(gpa);
        errdefer o.deinit();
        return .{
            .gpa = gpa,
            .options = options,
            .out = .{ .gpa = gpa },
            .inbox = .{ .gpa = gpa },
            .objects = o,
            .buffers = .{ .source = source },
            .system = system,
            .keyboard = .{ .keymap = system.keymap },
        };
    }

    /// Descriptors received that no message took are closed.
    pub fn deinit(self: *Session) void {
        clipboards.deinit(self);
        cursors.deinit(self);
        while (self.inbox.takeFd()) |fd| self.system.files.close(fd);
        self.buffers.deinit(&self.out);
        self.queue.deinit(self.gpa);
        self.objects.deinit();
        self.inbox.deinit();
        self.out.deinit();
    }

    /// Asks for the registry, and for a `sync` to know when it has said all it has.
    pub fn start(self: *Session) Error!void {
        const registry = try self.objects.create(.registry);
        errdefer self.objects.remove(registry);
        self.ids.set(.registry, registry);
        try self.out.send(1, @intFromEnum(protocol.Display.get_registry), .{registry});
        const callback = try self.objects.create(.callback);
        errdefer self.objects.remove(callback);
        try self.out.send(1, @intFromEnum(protocol.Display.sync), .{callback});
    }

    /// The next event for the app, in order.
    pub fn pop(self: *Session) ?events.Event {
        if (self.queue.items.len == 0) return null;
        return self.queue.orderedRemove(0);
    }

    /// Bytes read from the socket, and the descriptors that came with them (the session's to close): every message in
    /// them is handled.
    pub fn feed(self: *Session, data: []const u8, fds: []const i32) Error!void {
        try self.inbox.feedFds(fds);
        try self.inbox.feed(data);
        while (try self.inbox.next()) |message| try self.dispatch(message);
    }

    /// The time is `now`, in milliseconds of the driver's clock: a key held repeats when it is due, and a paste nobody
    /// answers is given up.
    pub fn tick(self: *Session, now: i64) Error!void {
        try keyboards.tick(self, now);
        try clipboards.tick(self, now);
    }

    /// When `tick` has something to do, null when nothing.
    pub fn deadline(self: *const Session) ?i64 {
        const key = keyboards.deadline(&self.keyboard) orelse return clipboards.deadline(&self.clipboard);
        return @min(key, clipboards.deadline(&self.clipboard) orelse key);
    }

    /// `text` becomes the clipboard's; false when the compositor has no clipboard.
    pub fn copy(self: *Session, text: []const u8) Error!bool {
        return clipboards.copy(self, text);
    }

    /// Asks for the clipboard's text, which a `paste` event brings.
    pub fn paste(self: *Session) Error!void {
        try clipboards.paste(self);
    }

    /// The end of the pipe a paste is read from, while one is: the driver reads it into `pasteData` until it ends,
    /// then calls `pasteDone`.
    pub fn pasting(self: *const Session) ?i32 {
        return self.clipboard.reading;
    }

    pub fn pasteData(self: *Session, bytes: []const u8) Error!void {
        try clipboards.pasteData(self, bytes);
    }

    pub fn pasteDone(self: *Session) Error!void {
        try clipboards.pasteDone(self);
    }

    fn dispatch(self: *Session, message: wire.Message) Error!void {
        const interface = self.objects.get(message.object) orelse return;
        var args: wire.Args = .{ .data = message.body, .inbox = &self.inbox };
        switch (interface) {
            .display => try self.onDisplay(message.opcode, &args),
            .registry => try self.onRegistry(message.opcode, &args),
            .callback => try self.createWindow(),
            .buffer => try self.onBuffer(message.object),
            .surface => try self.onSurface(message.opcode, &args),
            .seat => try self.onSeat(message.opcode, &args),
            .pointer, .keyboard, .data_device, .data_offer, .data_source => try self.input(interface, message, &args),
            .wm_base => try self.out.send(self.ids.get(.wm_base), protocol.wm_base_pong, .{try args.uint()}),
            .xdg_surface => try self.onConfigure(try args.uint()),
            .toplevel => try self.onToplevel(message.opcode, &args),
            .decoration => self.client_decoration = (try args.uint()) == protocol.decoration_client_side,
            .scale => try self.setScale(@intCast(try args.uint())),
            .output => try outputs.on(self, message.opcode, &args),
            else => {},
        }
    }

    fn input(self: *Session, interface: Interface, message: wire.Message, args: *wire.Args) Error!void {
        switch (interface) {
            .pointer => try pointers.on(self, message.opcode, args),
            .keyboard => try keyboards.on(self, message.opcode, args),
            .data_device => try clipboards.onDevice(self, message.opcode, args),
            .data_offer => try clipboards.onOffer(self, message.object, message.opcode, args),
            else => try clipboards.onSource(self, message.object, message.opcode, args),
        }
    }

    fn onDisplay(self: *Session, opcode: u16, args: *wire.Args) Error!void {
        if (opcode == protocol.display_delete_id) return self.objects.remove(try args.uint());
        self.failure = .{ try args.uint(), try args.uint() };
        return error.ProtocolError;
    }

    fn onRegistry(self: *Session, opcode: u16, args: *wire.Args) Error!void {
        if (opcode != protocol.registry_global) return;
        const name = try args.uint();
        const interface = try args.string();
        const version = try args.uint();
        for (std.enums.values(Interface)) |known| {
            const wanted = known.global() orelse continue;
            if (!std.mem.eql(u8, wanted, interface) or self.globals.get(known) != null) continue;
            self.globals.set(known, .{ .name = name, .version = @min(version, known.version()), .interface = wanted });
        }
    }

    /// Binds a global: its new id, or 0 when the compositor does not have it.
    pub fn bind(self: *Session, interface: Interface) Error!u32 {
        const global = self.globals.get(interface) orelse return 0;
        const id = try self.objects.create(interface);
        errdefer self.objects.remove(id);
        self.ids.set(interface, id);
        try self.out.send(self.ids.get(.registry), protocol.registry_bind, .{ global.name, global.interface, global.version, id });
        return id;
    }

    /// Once the registry is complete: the window, and what it asks of the compositor, in the order the protocol needs.
    fn createWindow(self: *Session) Error!void {
        for ([_]Interface{ .compositor, .shm, .wm_base }) |needed| {
            if (self.globals.get(needed) == null) return error.MissingGlobal;
        }
        const wanted = [_]Interface{
            .compositor,
            .shm,
            .wm_base,
            .seat,
            .decoration_manager,
            .viewporter,
            .scale_manager,
            .data_device_manager,
            .output,
        };
        for (wanted) |interface| _ = try self.bind(interface);
        const manager = self.ids.get(.data_device_manager);
        const seat = self.ids.get(.seat);
        if (manager != 0 and seat != 0) _ = try self.child(.data_device, manager, protocol.data_device_manager_get_device, .{seat});
        const surface = try self.child(.surface, self.ids.get(.compositor), 0, .{});
        const shell = try self.child(.xdg_surface, self.ids.get(.wm_base), protocol.wm_base_get_xdg_surface, .{surface});
        const toplevel = try self.child(.toplevel, shell, protocol.xdg_surface_get_toplevel, .{});
        try self.out.send(toplevel, @intFromEnum(protocol.Toplevel.set_title), .{self.options.title});
        try self.out.send(toplevel, @intFromEnum(protocol.Toplevel.set_app_id), .{self.options.app_id});
        try self.decorate(surface, toplevel);
        try self.out.send(surface, @intFromEnum(protocol.Surface.commit), .{});
    }

    /// An object made by `parent` with request `opcode`: its new id comes first, then `extra`.
    pub fn child(self: *Session, interface: Interface, parent: u32, opcode: u16, extra: anytype) Error!u32 {
        const id = try self.objects.create(interface);
        errdefer self.objects.remove(id);
        self.ids.set(interface, id);
        try self.out.send(parent, opcode, .{id} ++ extra);
        return id;
    }

    /// The compositor draws the bar if it can; the fractional scale needs the viewport to cut the buffer to the window.
    fn decorate(self: *Session, surface: u32, toplevel: u32) Error!void {
        const manager = self.ids.get(.decoration_manager);
        if (manager != 0) {
            const made = try self.child(.decoration, manager, protocol.decoration_manager_get, .{toplevel});
            try self.out.send(made, protocol.decoration_set_mode, .{protocol.decoration_server_side});
        }
        const viewporter = self.ids.get(.viewporter);
        const scaler = self.ids.get(.scale_manager);
        if (viewporter == 0 or scaler == 0) return;
        _ = try self.child(.viewport, viewporter, protocol.viewporter_get_viewport, .{surface});
        _ = try self.child(.scale, scaler, protocol.scale_manager_get, .{surface});
    }

    fn onBuffer(self: *Session, id: u32) Error!void {
        if (!self.buffers.released(id) or !self.starved) return;
        self.starved = false;
        try self.queue.append(self.gpa, .redraw);
    }

    fn onSurface(self: *Session, opcode: u16, args: *wire.Args) Error!void {
        if (opcode != protocol.surface_preferred_buffer_scale) return;
        self.whole_scale = @intCast(@max(try args.uint(), 1));
        if (self.ids.get(.scale) == 0) try self.setScale(self.whole_scale * 120);
    }

    fn setScale(self: *Session, scale: u16) Error!void {
        if (scale == self.geometry.scale or scale == 0) return;
        self.geometry.scale = scale;
        try self.queue.append(self.gpa, .{ .configure = self.configured() });
    }

    fn onToplevel(self: *Session, opcode: u16, args: *wire.Args) Error!void {
        if (opcode == protocol.toplevel_close) return self.queue.append(self.gpa, .close);
        if (opcode != protocol.toplevel_configure) return;
        const width = try args.int();
        const height = try args.int();
        try self.geometry.configure(width, height, try args.array());
    }

    /// The `configure` of the window's surface: the state of the last `toplevel.configure` is final.
    fn onConfigure(self: *Session, serial: u32) Error!void {
        self.output.applied = true;
        self.output.acked = true;
        try self.out.send(self.ids.get(.xdg_surface), protocol.xdg_surface_ack_configure, .{serial});
        try self.queue.append(self.gpa, .{ .configure = self.configured() });
    }

    fn configured(self: *const Session) events.Configure {
        const size = self.geometry.physical();
        return .{ .width = size[0], .height = size[1], .scale = self.geometry.scale, .client_decoration = self.decorated() };
    }

    /// The title bar is the client's to draw.
    pub fn decorated(self: *const Session) bool {
        return self.client_decoration and !self.geometry.fullscreen;
    }

    /// Where the app may draw, in physical pixels.
    pub fn content(self: *const Session) commands.Rect {
        const decoration = @import("infrastructure/ui/platform/linux/decoration.zig");
        const logical = decoration.content(self.geometry.frame(), self.decorated());
        const scale = self.geometry.scale;
        const top = decoration.pixels(logical.y, scale);
        const size = self.geometry.physical();
        return .{ .x = 0, .y = top, .w = @intCast(size[0]), .h = @as(i32, @intCast(size[1])) - top };
    }

    /// A pointer and a keyboard, once each, while the seat has them: one taken off is let go, so that the next one, or
    /// the same put back, is asked for again.
    fn onSeat(self: *Session, opcode: u16, args: *wire.Args) Error!void {
        if (opcode != protocol.seat_capabilities) return;
        const capabilities = try args.uint();
        if (capabilities & protocol.seat_pointer != 0) {
            try self.device(.pointer, protocol.seat_get_pointer);
        } else if (try self.unplugged(.pointer, protocol.pointer_release)) try pointers.gone(self);
        if (capabilities & protocol.seat_keyboard != 0) {
            try self.device(.keyboard, protocol.seat_get_keyboard);
        } else if (try self.unplugged(.keyboard, protocol.keyboard_release)) keyboards.gone(&self.keyboard);
    }

    fn device(self: *Session, interface: Interface, request: u16) Error!void {
        if (self.ids.get(interface) != 0) return;
        const id = try self.child(interface, self.ids.get(.seat), request, .{});
        if (interface == .pointer) try cursors.attach(self, id);
    }

    /// Lets the device go, when there is one: true then. What still comes from it is read until the compositor says its
    /// id is free, as its descriptors must be.
    fn unplugged(self: *Session, interface: Interface, request: u16) Error!bool {
        const id = self.ids.get(interface);
        if (id == 0) return false;
        self.ids.set(interface, 0);
        if (seatVersion(self) >= protocol.seat_release) try self.out.send(id, request, .{});
        return true;
    }

    /// A buffer of the size of the window to draw in, the buffers made again when the size or the scale changed; null
    /// when the compositor holds both, and then a `redraw` comes as soon as it lets one go; null too before the first
    /// configure, when a buffer is an error of the protocol (the configure asks for the frame).
    pub fn acquire(self: *Session) Error!?buffers.Target {
        if (!self.output.acked) return null;
        const size = self.geometry.physical();
        if (size[0] != self.buffers.width or size[1] != self.buffers.height) {
            try self.buffers.resize(.{ .objects = &self.objects, .out = &self.out, .shm = self.ids.get(.shm) }, size[0], size[1]);
        }
        const target = self.buffers.acquire();
        self.starved = target == null;
        return target;
    }

    /// Shows `target`, drawn inside `dirty` (physical pixels).
    pub fn commit(self: *Session, target: buffers.Target, dirty: []const commands.Rect) Error!void {
        try self.tell();
        const surface = self.ids.get(.surface);
        try self.out.send(surface, @intFromEnum(protocol.Surface.attach), .{ target.buffer, @as(i32, 0), @as(i32, 0) });
        for (dirty) |rect| {
            try self.out.send(surface, @intFromEnum(protocol.Surface.damage_buffer), .{ rect.x, rect.y, rect.w, rect.h });
        }
        try self.out.send(surface, @intFromEnum(protocol.Surface.commit), .{});
        self.buffers.shown(target);
    }

    /// The window's size in logical pixels, and the buffer's scale, when they are not what the compositor knows.
    fn tell(self: *Session) Error!void {
        const now = self.geometry;
        if (self.told.scale == now.scale and self.told.width == now.width and self.told.height == now.height) return;
        self.told = .{ .scale = now.scale, .width = now.width, .height = now.height };
        const viewport = self.ids.get(.viewport);
        if (viewport != 0) return self.out.send(viewport, protocol.viewport_set_destination, .{ now.width, now.height });
        try self.out.send(self.ids.get(.surface), @intFromEnum(protocol.Surface.set_buffer_scale), .{@as(i32, self.whole_scale)});
    }
};
