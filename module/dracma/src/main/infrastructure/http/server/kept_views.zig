//! What the screens of a client show after a change it made, in the answer that says it was kept: the client names them
//! in the field `x-dracma-views` (paths under its ledger, query included, separated by spaces), and each is worked out by
//! its own route on the ledger the change was made on, still in memory. The ledger is not read again, and the client has
//! nothing to ask. One that cannot be shown is left out: the client then asks for it, as when it opens the screen.
const std = @import("std");

const Loaded = @import("application/ports/shared_ledger.zig").Loaded;
const messages = @import("commons/protocol/http/message.zig");
const Response = messages.Response;
const WebRequest = @import("commons/web/request.zig").WebRequest;
const screens = @import("infrastructure/http/server/screen_routes.zig");
const view_wire = @import("infrastructure/http/wire/view_wire.zig");
const View = view_wire.View;

/// The most views of one answer: a screen, its panel and the drawer over it are three.
pub const views_max = 4;

/// `done`, which was kept, with what the client shows of `loaded`; `plain`, the answer without it, when that fails: the
/// change is kept either way.
pub fn answer(routes: screens.ScreenRoutes, req: *WebRequest, loaded: *Loaded, done: anytype, plain: Response) Response {
    var sent = done;
    sent.views = of(routes, req, loaded) catch return plain;

    const answers = @import("infrastructure/http/server/answers.zig");
    return answers.encode(req.arena, .ok, sent) catch plain;
}

fn of(routes: screens.ScreenRoutes, req: *WebRequest, loaded: *Loaded) ![]const View {
    var over = routes;
    over.given = loaded;
    var out: std.ArrayList(View) = .empty;
    var targets = std.mem.tokenizeScalar(u8, req.http.header(view_wire.field) orelse "", ' ');
    var asked: usize = 0;
    while (targets.next()) |target| : (asked += 1) {
        if (asked == views_max) break;
        const body = try shown(&over, req, target) orelse continue;
        try out.append(req.arena, .{ .path = target, .body = body });
    }
    return out.items;
}

/// What the route of `target` answers; null for no screen, or one that has nothing to show.
fn shown(over: *screens.ScreenRoutes, req: *WebRequest, target: []const u8) !?[]const u8 {
    const parser = @import("commons/protocol/http/parser.zig");
    var http: messages.Request = .{ .method = .get, .path = target };
    parser.splitTarget(req.arena, target, &http) catch |err| switch (err) {
        error.OutOfMemory => return err,
        else => return null,
    };
    for (screens.readers) |reader| {
        const rest = if (std.mem.startsWith(u8, http.path, reader.path)) http.path[reader.path.len..] else continue;
        if ((reader.param == null) != (rest.len == 0)) continue;
        const params = [_]messages.Param{.{ .name = reader.param orelse "", .value = rest }};
        var each: WebRequest = .{ .http = &http, .arena = req.arena, .params = &params };
        const response = try reader.call(over, &each);
        return if (response.status == .ok) response.body.bytes else null;
    }
    return null;
}
