const std = @import("std");
const gpa = std.testing.allocator;
const io = std.testing.io;
const net = std.Io.net;

const logger = @import("logger.zig");
const persistence = @import("persistence.zig");
const pg = persistence.postgresql;
const Reference = @import("scram_reference.zig").Reference;

const Message = struct { tag: u8, body: []const u8 };

/// The server end of a connection: reads what the client writes and answers with what the test scripts.
const Peer = struct {
    reader: net.Stream.Reader,
    writer: net.Stream.Writer,
    read_buffer: [4096]u8 = undefined,
    write_buffer: [4096]u8 = undefined,

    fn startup(self: *Peer) !void {
        const r = &self.reader.interface;
        const length = try r.takeInt(u32, .big);
        _ = try r.take(length - 4);
    }

    fn read(self: *Peer) !Message {
        const r = &self.reader.interface;
        const tag = try r.takeByte();
        const length = try r.takeInt(u32, .big);
        return .{ .tag = tag, .body = try r.take(length - 4) };
    }

    /// Reads the messages of an extended query, up to its `Sync`.
    fn query(self: *Peer) !void {
        while ((try self.read()).tag != 'S') {}
    }

    fn send(self: *Peer, tag: u8, body: []const u8) !void {
        const w = &self.writer.interface;
        try w.writeByte(tag);
        try w.writeInt(u32, @intCast(body.len + 4), .big);
        try w.writeAll(body);
        try w.flush();
    }

    fn authentication(self: *Peer, code: u32) !void {
        var body: [4]u8 = undefined;
        std.mem.writeInt(u32, &body, code, .big);
        try self.send('R', &body);
    }

    fn ready(self: *Peer) !void {
        try self.send('Z', "I");
    }

    /// Accepts any user without a password.
    fn welcome(self: *Peer) !void {
        try self.startup();
        try self.authentication(0);
        try self.send('S', "server_version\x0016\x00");
        try self.ready();
    }

    fn fail(self: *Peer, text: []const u8) !void {
        var body: [128]u8 = undefined;
        const written = try std.fmt.bufPrint(&body, "SERROR\x00M{s}\x00\x00", .{text});
        try self.send('E', written);
    }

    /// A `DataRow` with these columns; null is a NULL.
    fn row(self: *Peer, columns: []const ?[]const u8) !void {
        var body: [256]u8 = undefined;
        var w = std.Io.Writer.fixed(&body);
        try w.writeInt(u16, @intCast(columns.len), .big);
        for (columns) |column| {
            const value = column orelse {
                try w.writeInt(i32, -1, .big);
                continue;
            };
            try w.writeInt(i32, @intCast(value.len), .big);
            try w.writeAll(value);
        }
        try self.send('D', w.buffered());
    }
};

const Script = *const fn (*Peer) anyerror!void;

/// A PostgreSQL that listens on a loopback port, takes one connection and plays `script` on it.
const Fake = struct {
    server: net.Server,
    thread: std.Thread,
    port: u16,

    fn start(script: Script) !*Fake {
        const self = try gpa.create(Fake);
        errdefer gpa.destroy(self);
        const address = try net.IpAddress.parse("127.0.0.1", 0);
        self.server = try address.listen(io, .{});
        errdefer self.server.deinit(io);
        self.port = self.server.socket.address.getPort();
        self.thread = try std.Thread.spawn(.{}, serve, .{ self, script });
        return self;
    }

    fn serve(self: *Fake, script: Script) void {
        const stream = self.server.accept(io) catch return;
        defer stream.close(io);
        var peer: Peer = .{ .reader = undefined, .writer = undefined };
        peer.reader = stream.reader(io, &peer.read_buffer);
        peer.writer = stream.writer(io, &peer.write_buffer);
        script(&peer) catch {};
    }

    fn stop(self: *Fake) void {
        self.thread.join();
        self.server.deinit(io);
        gpa.destroy(self);
    }

    fn open(self: *const Fake) !*persistence.Connection {
        return pg.PgConnection.open(gpa, io, .{ .port = self.port, .database = "dracma", .user = "dracma", .password = "pencil" });
    }
};

fn expectOpenFails(script: Script, expected: anyerror) !void {
    const fake = try Fake.start(script);
    defer fake.stop();
    try std.testing.expectError(expected, fake.open());
}

fn welcomeOnly(peer: *Peer) !void {
    try peer.welcome();
    _ = peer.read() catch {};
}

fn clearText(peer: *Peer) !void {
    try peer.startup();
    try peer.authentication(3);
    const answer = try peer.read();
    if (!std.mem.eql(u8, answer.body, "pencil\x00")) return error.WrongPassword;
    try peer.authentication(0);
    try peer.send('K', "\x00\x00\x00\x01\x00\x00\x00\x02");
    try peer.ready();
    _ = peer.read() catch {};
}

test "opens with a clear text password and ignores the status messages" {
    const fake = try Fake.start(clearText);
    defer fake.stop();
    const connection = try fake.open();
    try std.testing.expect(connection.password_checked);
    connection.close();
}

fn scram(peer: *Peer) !void {
    try peer.startup();
    try peer.authentication(10);
    const initial = try peer.read();
    const first = initial.body[std.mem.indexOfScalar(u8, initial.body, 0).? + 1 + 4 ..];
    const nonce = first["n,,n=,r=".len..];
    const reference = try Reference.init(nonce, "pencil");
    var body: [160]u8 = undefined;
    const challenge = reference.challenge();
    std.mem.writeInt(u32, body[0..4], 11, .big);
    @memcpy(body[4..][0..challenge.len], challenge);
    try peer.send('R', body[0 .. 4 + challenge.len]);
    const final = try peer.read();
    if (!std.mem.endsWith(u8, final.body, &reference.proof)) return error.WrongProof;
    std.mem.writeInt(u32, body[0..4], 12, .big);
    _ = try std.fmt.bufPrint(body[4..], "v={s}", .{&reference.signature});
    try peer.send('R', body[0 .. 4 + 2 + 44]);
    try peer.authentication(0);
    try peer.ready();
    _ = peer.read() catch {};
}

test "opens with SCRAM-SHA-256" {
    const fake = try Fake.start(scram);
    defer fake.stop();
    const connection = try fake.open();
    try std.testing.expect(connection.password_checked);
    connection.close();
}

test "a server that asks no password opens, and the password is not taken as checked" {
    const fake = try Fake.start(welcomeOnly);
    defer fake.stop();
    const connection = try fake.open();
    try std.testing.expect(!connection.password_checked);
    connection.close();
}

fn scramBadSignature(peer: *Peer) !void {
    try peer.startup();
    try peer.authentication(10);
    const initial = try peer.read();
    const first = initial.body[std.mem.indexOfScalar(u8, initial.body, 0).? + 1 + 4 ..];
    const reference = try Reference.init(first["n,,n=,r=".len..], "pencil");
    var body: [160]u8 = undefined;
    const challenge = reference.challenge();
    std.mem.writeInt(u32, body[0..4], 11, .big);
    @memcpy(body[4..][0..challenge.len], challenge);
    try peer.send('R', body[0 .. 4 + challenge.len]);
    _ = try peer.read();
    try peer.send('R', "\x00\x00\x00\x0cv=AAAA");
}

test "a server that does not know the password is refused" {
    try expectOpenFails(scramBadSignature, error.AuthenticationFailed);
}

/// Begins SCRAM and then says `next`, a step of the authentication out of its turn.
fn outOfTurn(comptime next: u32) Script {
    return struct {
        fn run(peer: *Peer) !void {
            try peer.startup();
            try peer.authentication(10);
            _ = try peer.read();
            try peer.authentication(next);
        }
    }.run;
}

fn proofFirst(peer: *Peer) !void {
    try peer.startup();
    try peer.authentication(11);
}

test "a server that begins SCRAM and skips the proof that it knows the password is refused" {
    inline for (.{ 0, 3, 10, 12 }) |next| try expectOpenFails(outOfTurn(next), error.AuthenticationFailed);
    try expectOpenFails(proofFirst, error.AuthenticationFailed);
}

fn rejected(peer: *Peer) !void {
    try peer.startup();
    try peer.fail("password authentication failed");
}

fn wrongPassword(peer: *Peer) !void {
    try peer.startup();
    try peer.send('E', "SFATAL\x00C28P01\x00Mpassword authentication failed\x00\x00");
}

test "a user or a password the server does not take fails the authentication" {
    try expectOpenFails(wrongPassword, error.AuthenticationFailed);
}

test "keeps the message of an error of the server" {
    const fake = try Fake.start(rejected);
    defer fake.stop();
    try std.testing.expectError(pg.Error.Postgres, fake.open());
}

fn unsupported(peer: *Peer) !void {
    try peer.startup();
    try peer.authentication(5);
}

fn notAuthentication(peer: *Peer) !void {
    try peer.startup();
    try peer.send('Z', "I");
}

fn shortAuthentication(peer: *Peer) !void {
    try peer.startup();
    try peer.send('R', "\x00");
}

fn shortLength(peer: *Peer) !void {
    try peer.startup();
    try peer.writer.interface.writeAll("R\x00\x00\x00\x02");
    try peer.writer.interface.flush();
}

fn longLength(peer: *Peer) !void {
    try peer.startup();
    try peer.writer.interface.writeAll("R\x7f\x00\x00\x00");
    try peer.writer.interface.flush();
}

fn truncatedBody(peer: *Peer) !void {
    try peer.startup();
    try peer.writer.interface.writeAll("R\x00\x00\x00\x10\x00");
    try peer.writer.interface.flush();
}

fn silent(peer: *Peer) !void {
    try peer.startup();
}

fn rejectedAfterAuthentication(peer: *Peer) !void {
    try peer.startup();
    try peer.authentication(0);
    try peer.fail("database does not exist");
}

test "refuses what it cannot speak" {
    try expectOpenFails(unsupported, pg.Error.UnsupportedAuthentication);
    try expectOpenFails(notAuthentication, pg.Error.Protocol);
    try expectOpenFails(shortAuthentication, pg.Error.Protocol);
    try expectOpenFails(shortLength, pg.Error.Protocol);
    try expectOpenFails(longLength, pg.Error.Protocol);
}

test "reports a connection that goes away" {
    try expectOpenFails(truncatedBody, pg.Error.ConnectionLost);
    try expectOpenFails(silent, pg.Error.ConnectionLost);
    try expectOpenFails(rejectedAfterAuthentication, pg.Error.Postgres);
}

test "does not open without a server" {
    const address = try net.IpAddress.parse("127.0.0.1", 0);
    var server = try address.listen(io, .{});
    const port = server.socket.address.getPort();
    server.deinit(io);
    try std.testing.expectError(error.Unreachable, pg.PgConnection.open(gpa, io, .{ .port = port, .database = "d", .user = "u", .password = "p" }));
}

test "does not open on a host that is no name" {
    try std.testing.expectError(error.Unreachable, pg.PgConnection.open(gpa, io, .{ .host = "not a host", .database = "d", .user = "u", .password = "p" }));
}

test "opens on an address" {
    const fake = try Fake.start(welcomeOnly);
    defer fake.stop();
    const connection = try pg.PgConnection.open(gpa, io, .{ .host = "127.0.0.1", .port = fake.port, .database = "d", .user = "u", .password = "p" });
    connection.close();
}

fn queries(peer: *Peer) !void {
    try peer.welcome();
    try peer.query();
    try peer.send('1', "");
    try peer.send('2', "");
    try peer.row(&.{ "alpha", null, "", "tail" });
    try peer.row(&.{ "beta", "x", "y", "z" });
    try peer.send('C', "SELECT 2\x00");
    try peer.ready();
    try peer.query();
    try peer.fail("boom");
    try peer.ready();
    try peer.query();
    try peer.row(&.{"ignored"});
    try peer.send('Z', "");
    try peer.query();
    try peer.row(&.{"left"});
    try peer.row(&.{"over"});
    try peer.ready();
    try peer.query();
    try peer.fail("last");
}

test "reads rows in place, null and empty values apart" {
    const fake = try Fake.start(queries);
    defer fake.stop();
    const connection = try fake.open();
    defer connection.close();

    var rows = try connection.query("select $1, $2", &.{ "a", null });
    const first = (try rows.next()).?;
    try std.testing.expectEqualStrings("alpha", first.get(0).?);
    try std.testing.expectEqual(null, first.get(1));
    try std.testing.expectEqualStrings("", first.text(1));
    try std.testing.expectEqualStrings("", first.get(2).?);
    try std.testing.expectEqualStrings("tail", first.text(3));
    try std.testing.expectEqual(null, first.get(9));
    const second = (try rows.next()).?;
    try std.testing.expectEqualStrings("y", second.text(2));
    try std.testing.expectEqual(null, try rows.next());
    try std.testing.expectEqual(null, try rows.next());
    try std.testing.expectEqual(.none, connection.transaction);

    try std.testing.expectError(pg.Error.Postgres, connection.exec("select boom", &.{}));
    try std.testing.expectEqualStrings("boom", connection.lastMessage());

    try connection.exec("select 1", &.{});

    var leftovers = try connection.query("select 2", &.{});
    leftovers.finish();

    var last = try connection.query("select 3", &.{});
    last.finish();
    try std.testing.expect(connection.broken);
}

fn gone(peer: *Peer) !void {
    try peer.welcome();
}

test "marks the connection broken when the server goes away" {
    const fake = try Fake.start(gone);
    defer fake.stop();
    const connection = try fake.open();
    var failure: ?anyerror = null;
    var attempts: usize = 0;
    while (failure == null and attempts < 100) : (attempts += 1) {
        var rows = connection.query("select 1", &.{}) catch |err| {
            failure = err;
            break;
        };
        rows.finish();
    }
    try std.testing.expectEqual(pg.Error.ConnectionLost, failure.?);
    try std.testing.expect(connection.broken);
    connection.broken = false;
    connection.close();
}

/// Reads and says nothing, until the client closes.
fn mute(peer: *Peer) !void {
    while (true) _ = try peer.reader.interface.takeByte();
}

fn muteAfterWelcome(peer: *Peer) !void {
    try peer.welcome();
    try mute(peer);
}

fn impatient(fake: *const Fake, timeouts: persistence.Timeouts) !*persistence.Connection {
    return pg.PgConnection.open(gpa, io, .{ .port = fake.port, .database = "d", .user = "u", .password = "p", .timeouts = timeouts });
}

test "a server that takes the connection and never answers does not hold the open" {
    const fake = try Fake.start(mute);
    defer fake.stop();
    try std.testing.expectError(pg.Error.ConnectionLost, impatient(fake, .{ .connect_ms = 50 }));
}

test "a server silent for longer than the answer may take loses the connection, and later calls fail at once" {
    const fake = try Fake.start(muteAfterWelcome);
    defer fake.stop();
    const connection = try impatient(fake, .{ .response_ms = 300 });
    defer connection.close();
    const start = std.Io.Clock.awake.now(io).toMilliseconds();
    try std.testing.expectError(pg.Error.ConnectionLost, connection.exec("select 1", &.{}));
    const waited = std.Io.Clock.awake.now(io).toMilliseconds() - start;
    try std.testing.expect(waited >= 300 and waited < 5_000);
    try std.testing.expect(connection.broken);
    // Each would wait another 300 ms for an answer that never comes.
    for (0..100) |_| try std.testing.expectError(pg.Error.ConnectionLost, connection.exec("rollback", &.{}));
    for (0..100) |_| try std.testing.expectError(pg.Error.ConnectionLost, connection.script("rollback"));
    try std.testing.expect(std.Io.Clock.awake.now(io).toMilliseconds() - start < 10_000);
}

test "an idle connection proves it works within the time to connect, not the time of an answer" {
    const fake = try Fake.start(muteAfterWelcome);
    defer fake.stop();
    const connection = try impatient(fake, .{ .connect_ms = 500, .response_ms = 60_000 });
    defer connection.close();
    const start = std.Io.Clock.awake.now(io).toMilliseconds();
    try std.testing.expectError(pg.Error.ConnectionLost, connection.ping());
    try std.testing.expect(std.Io.Clock.awake.now(io).toMilliseconds() - start < 30_000);
}

/// Takes the limit of the session in the startup, then the new one as a parameter.
fn limits(peer: *Peer) !void {
    const r = &peer.reader.interface;
    const length = try r.takeInt(u32, .big);
    if (std.mem.find(u8, try r.take(length - 4), "statement_timeout\x00700\x00idle_in_transaction_session_timeout\x0060000\x00tcp_keepalives_idle\x0030\x00") == null) return error.NoLimit;
    try peer.authentication(0);
    try peer.ready();
    var bound = false;
    while (true) {
        const message = try peer.read();
        if (message.tag == 'B') bound = std.mem.find(u8, message.body, "\x00\x00\x00\x010") != null;
        if (message.tag == 'S') break;
    }
    if (!bound) return error.NoLimit;
    try peer.ready();
    try mute(peer);
}

test "the limit of a statement goes with the session, and changes with it" {
    const fake = try Fake.start(limits);
    defer fake.stop();
    const connection = try impatient(fake, .{ .statement_ms = 700 });
    defer connection.close();
    try connection.setTimeouts(connection.timeouts.unlimited());
    try std.testing.expectEqual(persistence.Timeouts{ .statement_ms = 0, .response_ms = 0, .idle_transaction_ms = 0 }, connection.timeouts);
    try std.testing.expectEqual(0, pg.PgConnection.of(connection).transport.socket.timeout_ms);
}

fn scripts(peer: *Peer) !void {
    try peer.welcome();
    const first = try peer.read();
    if (first.tag != 'Q' or !std.mem.eql(u8, first.body, "create schema a; create schema b\x00")) return error.WrongScript;
    try peer.send('C', "CREATE SCHEMA\x00");
    try peer.send('N', "SNOTICE\x00Mnothing\x00\x00");
    try peer.send('C', "CREATE SCHEMA\x00");
    try peer.ready();
    _ = try peer.read();
    try peer.send('E', "SERROR\x00C42601\x00Msyntax error\x00\x00");
    try peer.ready();
    _ = try peer.read();
    try peer.send('C', "SELECT 1\x00");
    try peer.send('Z', "T");
    _ = try peer.read();
    try peer.send('E', "SERROR\x00C42601\x00Msyntax error\x00\x00");
    try peer.send('Z', "E");
    _ = peer.read() catch {};
}

test "runs a script of many statements, and answers its error after the server is ready again" {
    const fake = try Fake.start(scripts);
    defer fake.stop();
    const connection = try fake.open();
    defer connection.close();

    try connection.script("create schema a; create schema b");
    try std.testing.expectError(pg.Error.Postgres, connection.script("create schema"));
    try std.testing.expectEqualStrings("syntax error", connection.lastMessage());
    try std.testing.expectEqualStrings("42601", connection.lastCode());
    try std.testing.expectEqual(.none, connection.transaction);
    try connection.script("select 1");
    try std.testing.expectEqual(.open, connection.transaction);
    try std.testing.expectError(pg.Error.Protocol, connection.script("select 1\x00; drop schema a"));
    try std.testing.expect(!connection.broken);
    try std.testing.expectError(pg.Error.Postgres, connection.script("selec 1"));
    try std.testing.expectEqual(.failed, connection.transaction);
}

test "a script on a server that went away marks the connection broken" {
    const fake = try Fake.start(gone);
    defer fake.stop();
    const connection = try fake.open();
    var failures: usize = 0;
    for (0..100) |_| connection.script("select 1") catch {
        failures += 1;
    };
    try std.testing.expectEqual(100, failures);
    try std.testing.expect(connection.broken);
    connection.broken = false;
    connection.close();
}

test "the password goes in clear only to this machine" {
    for ([_][]const u8{ "localhost", "127.0.0.1", "127.1.2.3", "::1" }) |host| try std.testing.expect(pg.onThisMachine(host));
    for ([_][]const u8{ "db", "10.0.0.1", "::2", "2001:db8::1" }) |host| try std.testing.expect(!pg.onThisMachine(host));
    const fake = try Fake.start(clearText);
    defer fake.stop();
    // An address of this machine that does not say so.
    const options: pg.Options = .{ .host = "0.0.0.0", .port = fake.port, .database = "d", .user = "u", .password = "pencil" };
    try std.testing.expectError(error.UnsupportedAuthentication, pg.PgConnection.open(gpa, io, options));
}

fn crowded(peer: *Peer) !void {
    try peer.startup();
    try peer.send('E', "SFATAL\x00C53300\x00Msorry, too many clients already\x00\x00");
}

/// Logs a statement with the driver at `level`, and expects one line for each of `expected`, ending as it.
fn expectLogged(level: logger.LogLevel, sql: []const u8, params: []const persistence.Param, expected: []const []const u8) !void {
    const MemoryChannel = @import("logger/memory_channel.zig").MemoryChannel;
    var sink = MemoryChannel.init(gpa);
    defer sink.deinit();
    const before = logger.level();
    logger.setChannel(sink.channel());
    logger.setLevel(level);
    defer {
        logger.deinit();
        logger.setLevel(before);
    }

    const statement_log = @import("persistence/driver/statement_log.zig");
    statement_log.sent(sql, params);
    try std.testing.expectEqual(expected.len, sink.count());
    for (expected, 0..) |end, index| try std.testing.expect(std.mem.endsWith(u8, sink.line(index), end));
}

test "the log has the SQL at trace, and its parameters in another line at verbose" {
    const sql = "select a\n    from t where b = $1 and c = $2";
    const shown = " - sql: select a from t where b = $1 and c = $2";
    const params = [_]persistence.Param{ "x\ny", null };
    try expectLogged(.debug, sql, &params, &.{});
    try expectLogged(.trace, sql, &params, &.{shown});
    try expectLogged(.verbose, sql, &params, &.{ shown, " - $1='x y', $2=null" });
    try expectLogged(.verbose, "select 'a'", &.{}, &.{" - sql: select 'a'"});
}

test "the log cuts a long parameter between characters" {
    const accents: [100][2]u8 = @splat("é".*);
    var long: [201]u8 = undefined;
    long[0] = 'a';
    @memcpy(long[1..], std.mem.sliceAsBytes(&accents));
    var expected: [160]u8 = undefined;
    const cut = try std.fmt.bufPrint(&expected, " - $1='{s}'... (201 bytes)", .{long[0..127]});
    try expectLogged(.verbose, "select $1", &.{&long}, &.{ " - sql: select $1", cut });
}

test "the log never has a password nor its hash" {
    try expectLogged(.trace, "create role \"52998224725\" login password 'x'", &.{}, &.{" - sql: create role ***"});
    const update = "update u set txt_password = $2 where c = $1";
    try expectLogged(.verbose, update, &.{ "1", "x" }, &.{ update, " - $1=***, $2=***" });
    const delete = "delete from s where txt_hash = $1";
    try expectLogged(.verbose, delete, &.{"x"}, &.{ delete, " - $1=***" });
}

fn crowdedRole(peer: *Peer) !void {
    try peer.startup();
    try peer.authentication(0);
    try peer.send('E', "SFATAL\x00C53300\x00Mtoo many connections for role\x00\x00");
}

test "a server with no room for one more connection says so, before or after the authentication" {
    try expectOpenFails(crowded, error.TooManyConnections);
    try expectOpenFails(crowdedRole, error.TooManyConnections);
}

fn dates(peer: *Peer) !void {
    const r = &peer.reader.interface;
    const length = try r.takeInt(u32, .big);
    const asked = try r.take(length - 4);
    if (std.mem.find(u8, asked, "\x00DateStyle\x00ISO\x00") == null) return error.NoDateStyle;
    try peer.authentication(0);
    try peer.ready();
    _ = peer.read() catch {};
}

test "the session asks for dates in ISO, whatever the server is set to" {
    const fake = try Fake.start(dates);
    defer fake.stop();
    const connection = try fake.open();
    connection.close();
}

fn lateFailure(peer: *Peer) !void {
    try peer.welcome();
    for (0..2) |_| {
        try peer.query();
        try peer.row(&.{"1"});
        try peer.row(&.{"2"});
        try peer.fail("deferred constraint");
        try peer.ready();
    }
    try peer.query();
    try peer.row(&.{"1"});
    try peer.ready();
    _ = peer.read() catch {};
}

test "an error after the rows read is answered by end, and dropped by finish" {
    const fake = try Fake.start(lateFailure);
    defer fake.stop();
    const connection = try fake.open();
    defer connection.close();
    var rows = try connection.query("insert", &.{});
    try std.testing.expectEqualStrings("1", (try rows.next()).?.text(0));
    try std.testing.expectError(error.Postgres, rows.end());
    var again = try connection.query("insert", &.{});
    try std.testing.expectEqualStrings("1", (try again.next()).?.text(0));
    again.finish();
    var whole = try connection.query("insert", &.{});
    try whole.end();
    try std.testing.expect(!connection.broken);
}
