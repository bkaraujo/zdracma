//! How a session begins: the startup message and the proof of the password (SCRAM-SHA-256, or in clear to a server on
//! this machine).
const std = @import("std");

const cripto = @import("cripto.zig");
const logger = @import("logger.zig");
const messages = @import("persistence/provider/postgresql/messages.zig");
const types = @import("persistence/provider/postgresql/types.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "commons.persistence.provider.postgresql";

/// Protocol 3.0, as the startup message has it: the major version in the high 16 bits, the minor in the low ones.
const protocol_version = 196608;

/// The server watches the connection as `Socket.connect` does on this side: a client that vanished (the machine off, the
/// network cut) loses its session in about a minute, and with it its locks and the claim on the database, instead of the
/// two hours of the system. A connection of a Unix socket ignores them.
const watched = "tcp_keepalives_idle\x0030\x00tcp_keepalives_interval\x0010\x00tcp_keepalives_count\x003\x00tcp_user_timeout\x0060000\x00";

pub fn startup(self: *types.PgConnection, options: types.Options) !void {
    logger.verbose(module_name, "conn starting", .{});
    var buffer: [1024]u8 = undefined;
    var body = std.Io.Writer.fixed(&buffer);
    try body.writeInt(u32, protocol_version, .big);
    try body.print("user\x00{s}\x00database\x00{s}\x00", .{ options.user, options.database });
    try body.print("client_encoding\x00UTF8\x00DateStyle\x00ISO\x00search_path\x00\"{s}\"\x00", .{options.schema});
    try body.print("statement_timeout\x00{d}\x00", .{options.timeouts.statement_ms});
    try body.print("idle_in_transaction_session_timeout\x00{d}\x00", .{options.timeouts.idle_transaction_ms});
    try body.writeAll(watched ++ "\x00");
    const w = &self.transport.writer.interface;
    try w.writeInt(u32, @intCast(body.end + 4), .big);
    try w.writeAll(body.buffered());
    try w.flush();
}

pub fn authenticate(self: *types.PgConnection, options: types.Options) !void {
    logger.verbose(module_name, "conn authentication", .{});
    var random: [18]u8 = undefined;
    self.io.random(&random);
    var client = cripto.scram.Client.init(random);
    var proof: types.Proof = .none;
    while (true) {
        const message = try messages.receive(self);
        if (message.tag == 'E') return unauthorized(self, message.body);
        if (message.tag != 'R' or message.body.len < 4) return types.Error.Protocol;
        const data = message.body[4..];
        const step = std.mem.readInt(u32, message.body[0..4], .big);
        proof = proof.after(step) orelse return types.Error.AuthenticationFailed;
        switch (step) {
            0 => return,
            3 => {
                // There is no TLS here: across a network anyone on the way would read it.
                if (!onThisMachine(options.host)) return types.Error.UnsupportedAuthentication;
                try sendPassword(self, options.password);
                self.connection.password_checked = true;
            },
            10 => try sendSaslInitial(self, client.first()),
            11 => try sendRaw(self, try client.final(options.password, data)),
            12 => {
                try client.verify(data);
                self.connection.password_checked = true;
            },
            else => return types.Error.UnsupportedAuthentication,
        }
    }
}

/// After `step`, the code of an authentication message; null when it is out of its turn.
pub fn after(self: types.Proof, step: u32) ?types.Proof {
    return switch (step) {
        0 => if (self == .none or self == .proven) self else null,
        10 => if (self == .none) .first else null,
        11 => if (self == .first) .final else null,
        12 => if (self == .final) .proven else null,
        else => if (self == .none) self else null,
    };
}

/// An error before the session: the user or the password not taken, or another error of the server.
fn unauthorized(self: *types.PgConnection, body: []const u8) types.Error {
    const failure = messages.refused(self, body);
    const code = self.connection.lastCode();
    if (std.mem.eql(u8, code, "28P01") or std.mem.eql(u8, code, "28000")) return types.Error.AuthenticationFailed;
    return failure;
}

fn sendPassword(self: *types.PgConnection, password: []const u8) !void {
    const w = &self.transport.writer.interface;
    try messages.header(w, 'p', password.len + 1);
    try w.writeAll(password);
    try w.writeByte(0);
    try w.flush();
}

fn sendSaslInitial(self: *types.PgConnection, first: []const u8) !void {
    const w = &self.transport.writer.interface;
    try messages.header(w, 'p', cripto.scram.mechanism.len + 1 + 4 + first.len);
    try w.writeAll(cripto.scram.mechanism ++ "\x00");
    try w.writeInt(u32, @intCast(first.len), .big);
    try w.writeAll(first);
    try w.flush();
}

fn sendRaw(self: *types.PgConnection, data: []const u8) !void {
    const w = &self.transport.writer.interface;
    try messages.header(w, 'p', data.len);
    try w.writeAll(data);
    try w.flush();
}

/// Whether `host` is this machine, by its loopback address.
pub fn onThisMachine(host: []const u8) bool {
    if (std.mem.eql(u8, host, "localhost")) return true;
    const address = std.Io.net.IpAddress.parse(host, 0) catch return false;
    return switch (address) {
        .ip4 => |ip4| ip4.bytes[0] == 127,
        .ip6 => |ip6| std.mem.eql(u8, &ip6.bytes, &(@as([15]u8, @splat(0)) ++ .{1})),
    };
}
