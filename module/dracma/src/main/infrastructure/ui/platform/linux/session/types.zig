// imports: 12
//! The types of `platform/linux/session`. The functions are in the other files of the directory; a type names the ones
//! that are its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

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
const sessions = @import("infrastructure/ui/platform/linux/session/session.zig");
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

    pub const init = sessions.init;
    pub const deinit = sessions.deinit;
    pub const start = sessions.start;
    pub const pop = sessions.pop;
    pub const feed = sessions.feed;
    pub const tick = sessions.tick;
    pub const deadline = sessions.deadline;
    pub const copy = sessions.copy;
    pub const paste = sessions.paste;
    pub const pasting = sessions.pasting;
    pub const pasteData = sessions.pasteData;
    pub const pasteDone = sessions.pasteDone;
    pub const bind = sessions.bind;
    pub const child = sessions.child;
    pub const decorated = sessions.decorated;
    pub const content = sessions.content;
    pub const acquire = sessions.acquire;
    pub const commit = sessions.commit;
};
