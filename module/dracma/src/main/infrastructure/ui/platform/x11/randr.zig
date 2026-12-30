//! The monitors of the X screen, from RandR 1.5 (`RRGetMonitors`), so the window opens in the middle of one of them
//! with the size `placement.zig` gives it. Without RandR, or with an older one, the whole screen counts as the monitor
//! (with two monitors side by side, the window then opens between them).
const placement = @import("infrastructure/ui/platform/placement.zig");
const sessions = @import("infrastructure/ui/platform/x11/session.zig");
const Error = sessions.Error;
const Session = sessions.Session;
const wire = @import("infrastructure/ui/platform/x11/wire.zig");

/// The name `QueryExtension` asks the server for.
pub const extension_name = "RANDR";
/// Minor opcodes of RandR, under the major opcode the server gives the extension.
pub const query_version = 0;
pub const get_monitors = 42;
/// The version asked for: `RRGetMonitors` came with 1.5.
pub const version: [2]u32 = .{ 1, 5 };

/// RandR as the server has it: its major opcode (0 when it has none), and the monitor the window opens on (null
/// until the server said, or when it can't).
pub const RandR = struct { major: u8 = 0, monitor: ?placement.Rect = null };

/// The answers about RandR: whether the server has it, its version, its monitors. Each may ask the next.
pub fn onReply(session: *Session, kind: sessions.Kind, reply: []const u8) Error!void {
    switch (kind) {
        .randr => if (reply[8] != 0) {
            session.randr.major = reply[9];
            try ask(session, query_version, &version, .randr_version);
        },
        .randr_version => if (atLeast(.{ wire.read32(reply, 8), wire.read32(reply, 12) })) {
            try ask(session, get_monitors, &.{ session.setup.root, 1 }, .monitors);
        },
        else => session.randr.monitor = pick(reply),
    }
}

/// Whether `given` is RandR 1.5 or later.
fn atLeast(given: [2]u32) bool {
    return given[0] > version[0] or (given[0] == version[0] and given[1] >= version[1]);
}

/// A request of RandR that has a reply: the window waits for it too.
fn ask(session: *Session, minor: u8, fields: []const u32, kind: sessions.Kind) Error!void {
    const sequence = try session.out.begin(session.randr.major, minor);
    for (fields) |field| try session.out.card32(field);
    try session.out.end(session.setup.max_request);
    try session.expect(sequence, kind);
    session.waiting += 1;
}

/// Where the first monitor is in the reply of `RRGetMonitors`.
const monitors_at = 32;
/// Bytes of a monitor in that reply, before the 4 of each of its outputs.
const monitor_size = 24;

/// The monitor of a `RRGetMonitors` reply the window opens on: the primary one, or the first when none is; null when
/// the reply lists none. A reply is never shorter than 32 bytes.
pub fn pick(reply: []const u8) ?placement.Rect {
    const count = wire.read32(reply, 12);
    var first: ?placement.Rect = null;
    var at: usize = monitors_at;
    for (0..count) |_| {
        if (at + monitor_size > reply.len) break;
        const info = reply[at..];
        const rect: placement.Rect = .{
            .x = wire.readSigned16(info, 8),
            .y = wire.readSigned16(info, 10),
            .width = wire.read16(info, 12),
            .height = wire.read16(info, 14),
        };
        if (info[4] != 0) return rect;
        if (first == null) first = rect;
        at += monitor_size + @as(usize, wire.read16(info, 6)) * 4;
    }
    return first;
}

/// Where the window opens and how big: on the monitor RandR named, or on the whole screen.
pub fn window(session: *const Session) placement.Rect {
    const screen: placement.Rect = .{ .width = session.setup.pixels[0], .height = session.setup.pixels[1] };
    return placement.place(session.randr.monitor orelse screen);
}

/// `WM_NORMAL_HINTS` of a window at `rect`: the position and the size, as the program's (`PPosition`, `PSize`) and the
/// user's (`USPosition`, `USSize`), which window managers keep rather than place the window themselves.
pub fn normalHints(rect: placement.Rect) [18]u32 {
    const us_position = 0x1;
    const us_size = 0x2;
    const p_position = 0x4;
    const p_size = 0x8;
    var hints: [18]u32 = @splat(0);
    hints[0] = us_position | us_size | p_position | p_size;
    hints[1] = @bitCast(rect.x);
    hints[2] = @bitCast(rect.y);
    hints[3] = rect.width;
    hints[4] = rect.height;
    return hints;
}
