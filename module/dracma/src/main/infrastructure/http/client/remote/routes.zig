//! The functions of `client/remote`; the types name the ones that are their methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const logger = @import("commons/logger.zig");
const http = @import("commons/protocol/http.zig");
const Refusal = @import("domain/shared.zig").refusal.Refusal;
const types = @import("infrastructure/http/client/remote/types.zig");
const Error = types.Error;
const Transport = types.Transport;

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.http.client.remote";

pub fn send(self: Transport, arena: Allocator, call: http.Call) Error!http.Reply {
    return self.send_fn(self.context, arena, call);
}

/// The transport over the HTTP client of `commons`; valid while `client` is.
pub fn transportOf(client: *http.Client) Transport {
    return .{ .context = client, .send_fn = sendHttp };
}

// coverage: off
fn sendHttp(context: *anyopaque, arena: Allocator, call: http.Call) Error!http.Reply {
    const client: *http.Client = @ptrCast(@alignCast(context));
    return client.send(arena, call) catch |err| switch (err) {
        error.Unreachable => error.Unreachable,
        error.OutOfMemory => error.OutOfMemory,
        else => {
            logger.warn(module_name, "call to the server failed: {t}", .{err});
            return error.Failed;
        },
    };
}

/// What the server answered: its status and, when it sent one, the body as a `T`; a refusal comes as `Refused`.
pub fn Outcome(comptime T: type) type {
    return union(enum) {
        done: T,
        refused: struct { status: http.Status, refusal: Refusal },
    };
}

/// The server cannot be reached: Entrar shows it.
pub const unreachable_refusal = Refusal.rule("server.unreachable");

pub fn failed(path: []const u8, code: u16) Error {
    logger.warn(module_name, "unexpected answer {d} to {s}", .{ code, path });
    return error.Failed;
}

// unwraps: 1
pub fn encode(arena: Allocator, value: anytype) Allocator.Error![]const u8 {
    const protobuf = @import("commons/protobuf.zig");
    const bytes = try arena.alloc(u8, protobuf.encodedSize(value));
    var out = std.Io.Writer.fixed(bytes);
    // Sized by `encodedSize`: it fits.
    protobuf.encode(&out, value) catch unreachable;
    return bytes;
}

/// `/api/v1` and `rest`, with the id in text where `{}` is.
pub fn route(arena: Allocator, comptime rest: []const u8, id: [16]u8) Allocator.Error![]const u8 {
    const ids = @import("domain/shared.zig").id;
    var text: [36]u8 = undefined;
    return std.fmt.allocPrint(arena, "/api/v1" ++ rest, .{ids.text(id, &text)});
}

/// `route` with two ids.
pub fn route2(arena: Allocator, comptime rest: []const u8, first: [16]u8, second: [16]u8) Allocator.Error![]const u8 {
    const ids = @import("domain/shared.zig").id;
    var one: [36]u8 = undefined;
    var two: [36]u8 = undefined;
    return std.fmt.allocPrint(arena, "/api/v1" ++ rest, .{ ids.text(first, &one), ids.text(second, &two) });
}
