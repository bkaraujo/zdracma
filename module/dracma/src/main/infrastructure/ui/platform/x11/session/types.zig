// imports: 11
//! The types of `platform/x11/session`. The functions are in the other files of the directory; a type names the ones
//! that are its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const events = @import("infrastructure/ui/platform/event.zig");
const buffers = @import("infrastructure/ui/platform/linux/buffers.zig");
const files = @import("infrastructure/ui/platform/linux/clipboard.zig");
const clipboards = @import("infrastructure/ui/platform/x11/clipboard.zig");
const images = @import("infrastructure/ui/platform/x11/image.zig");
const inputs = @import("infrastructure/ui/platform/x11/input.zig");
const protocol = @import("infrastructure/ui/platform/x11/protocol.zig");
const Atom = protocol.Atom;
const randrs = @import("infrastructure/ui/platform/x11/randr.zig");
const session = @import("infrastructure/ui/platform/x11/session/session.zig");
const setups = @import("infrastructure/ui/platform/x11/setup.zig");
const wire = @import("infrastructure/ui/platform/x11/wire.zig");

/// How the window presents itself, and on which screen of the server it opens.
pub const Options = struct {
    /// All live as long as the session.
    title: []const u8,
    app_id: []const u8,
    /// `_NET_WM_ICON`: its width, its height and its pixels, straight `0xAARRGGBB`; empty for none.
    icon: []const u32 = &.{},
    screen: u32 = 0,
    /// The `MIT-MAGIC-COOKIE-1` that lets the client in, when the server asks for one.
    cookie: ?[]const u8 = null,
};

/// What ends the session: an error of the server, no ids left, a request too long, or no memory.
pub const Error = error{ ProtocolError, OutOfIds, TooLong, ShmFailed } || setups.Error || Allocator.Error;

/// What the session asks of the system: the memory drawn in (a file in memory, which MIT-SHM hands to the server),
/// closing a descriptor, and the keyboard's layout (null when there is none, as in some tests).
pub const System = struct { memory: buffers.ShmSource, files: files.Files, layout: ?inputs.Layout = null };

/// What a reply answers.
pub const Kind = union(enum) { atom: Atom, shm, shm_version, resources, keysyms, modifier_map, paste, randr, randr_version, monitors };

/// A request sent whose reply has not come, by its sequence number.
const Pending = struct { sequence: u16, kind: Kind };

// fields: 21
pub const Session = struct {
    gpa: Allocator,
    options: Options,
    system: System,
    out: wire.Outbox,
    inbox: wire.Inbox,
    queue: std.ArrayList(events.Event) = .empty,
    setup: setups.Setup = undefined,
    ids: setups.Ids = .{ .base = 0, .mask = 0 },
    atoms: std.EnumArray(Atom, u32) = .initFill(protocol.atom_none),
    /// The requests whose replies have not come, in order.
    pending: std.ArrayList(Pending) = .empty,
    /// The replies the window waits for before it is made.
    waiting: u32 = 0,
    window: u32 = 0,
    gc: u32 = 0,
    /// The window's size in pixels of the screen, and the scale the desktop asks for (1/120).
    geometry: [2]u32 = .{ 0, 0 },
    scale: u16 = 120,
    image: images.Image = .{},
    randr: randrs.RandR = .{},
    input: inputs.Input = .{},
    clipboard: clipboards.Clipboard = .{},
    /// The time of the last key or click: what taking the selection and asking for it need.
    time: u32 = protocol.current_time,
    /// The error that ended it: its code and the request's major opcode.
    failure: ?[2]u8 = null,

    pub const init = session.init;
    pub const deinit = session.deinit;
    pub const start = session.start;
    pub const pop = session.pop;
    pub const feed = session.feed;
    pub const copy = session.copy;
    pub const paste = session.paste;
    pub const tick = session.tick;
    pub const deadline = session.deadline;
    pub const size = session.size;
    pub const atom = session.atom;
    pub const expect = session.expect;
    pub const request = session.request;
    pub const onReply = session.onReply;
    pub const name = session.name;
};
