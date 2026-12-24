//! The monitor the window opens on (`wl_output`): its mode and its scale say how big the window starts, as
//! `placement.zig` sizes it. Where it opens is the compositor's to choose: Wayland gives a client no way to place
//! its window. With more than one monitor, the first the compositor announced is the one used.
const sessions = @import("infrastructure/ui/platform/linux/session.zig");
const Session = sessions.Session;
const wire = @import("infrastructure/ui/platform/linux/wire.zig");

/// What the compositor said of the monitor: the pixels of the mode in use and its integer scale; `acked` once the window
/// got its first configure (a buffer attached before it is a protocol error); `applied` once the
/// window's size can no longer come from it (taken, or the compositor sized the window first).
pub const Output = struct { pixels: [2]u32 = .{ 0, 0 }, scale: u32 = 1, applied: bool = false, acked: bool = false };

pub fn on(session: *Session, opcode: u16, args: *wire.Args) sessions.Error!void {
    const output = &session.output;

    const protocol = @import("infrastructure/ui/platform/linux/protocol.zig");
    switch (@as(protocol.Output, @fromBackingInt(@intCast(opcode)))) {
        .mode => {
            const flags = try args.uint();
            const width = try args.int();
            const height = try args.int();
            if (flags & protocol.output_mode_current != 0) output.pixels = .{ @intCast(@max(width, 0)), @intCast(@max(height, 0)) };
        },
        .scale => output.scale = @intCast(@max(try args.int(), 1)),
        .done => apply(session),
        else => {},
    }
}

/// The window's size from the monitor, once, when it is known before the first configure of the window.
fn apply(session: *Session) void {
    const output = &session.output;
    if (output.applied or output.pixels[0] == 0 or output.pixels[1] == 0) return;
    output.applied = true;

    const placement = @import("infrastructure/ui/platform/placement.zig");
    const size = placement.logical(placement.size(output.pixels), output.scale);
    session.geometry.width = size[0];
    session.geometry.height = size[1];
}
