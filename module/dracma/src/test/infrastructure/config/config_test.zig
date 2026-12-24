const std = @import("std");

const config = @import("infrastructure/config/config.zig");

fn parse(arena: *std.heap.ArenaAllocator, text: []const u8) !config.Config {
    return config.parse(arena.allocator(), text);
}

test "what the file says replaces the defaults" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const found = try parse(&arena,
        \\dracma:
        \\  server:
        \\    persistence:
        \\      database:
        \\        host: db
        \\        port: 6000
        \\        connect_timeout_ms: 1000
        \\        statement_timeout_ms: 0
        \\      pool:
        \\        max_size: 3
        \\        validate_on_acquire: false
        \\    threads:
        \\      size: 4
        \\    http:
        \\      address: 0.0.0.0
        \\      max_connections: 2
        \\      max_size: 8
        \\      unknown: 1
    );
    try std.testing.expectEqualStrings("db", found.database.host);
    try std.testing.expectEqual(3, found.pool.max_size);
    try std.testing.expect(!found.pool.validate_on_acquire);
    try std.testing.expectEqual(2, found.http.max_connections);
    try std.testing.expectEqual(4, found.threads.size);
    try std.testing.expectEqual(256, found.threads.queue);
    try std.testing.expectEqual(8080, found.http.port);
    try std.testing.expectEqualStrings("0.0.0.0", found.http.address);
    const options = found.database.options("secret");
    try std.testing.expectEqual(6000, options.port);
    try std.testing.expectEqualStrings("secret", options.password);
    try std.testing.expectEqual(1000, options.timeouts.connect_ms);
    try std.testing.expectEqual(0, options.timeouts.statement_ms);
    try std.testing.expectEqual(40_000, options.timeouts.response_ms);
}

test "an empty file, or one without the server section, is all defaults" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const found = try parse(&arena, "");
    try std.testing.expectEqual(10, found.pool.max_size);
    const bare = try parse(&arena, "dracma:\n  mode: server");
    try std.testing.expectEqual(8080, bare.http.port);
    try std.testing.expectEqualStrings("127.0.0.1", bare.http.address);
    const elsewhere = try parse(&arena, "other: 1");
    try std.testing.expectEqual(8080, elsewhere.http.port);
}

test "a value of the wrong kind or out of range is refused" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const wrong = [_][]const u8{
        "dracma:\n  server:\n    http:\n      port: 70000",
        "dracma:\n  server:\n    http:\n      port: high",
        "dracma:\n  server:\n    persistence:\n      pool:\n        validate_on_acquire: 1",
        "dracma:\n  server:\n    persistence:\n      database:\n        host: 1",
    };
    for (wrong) |text| try std.testing.expectError(error.InvalidSetting, parse(&arena, text));
}

test "the standalone cache lives ten minutes unless the file says otherwise" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectEqual(600_000, (try parse(&arena, "dracma:\n  mode: standalone\n")).standalone.cache_ttl_ms);
    try std.testing.expectEqual(0, (try parse(&arena, "dracma:\n  standalone:\n    cache_ttl_ms: 0\n")).standalone.cache_ttl_ms);
}

test "the sessions of the server: idle time, sign up and wrong passwords" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const found = try parse(&arena,
        \\dracma:
        \\  server:
        \\    session:
        \\      idle_timeout_ms: 60000
        \\      signup: false
    );
    try std.testing.expectEqual(60000, found.session.idle_timeout_ms);
    try std.testing.expect(!found.session.signup);
    try std.testing.expectEqual(5, found.session.max_failures);
}

test "the web client is the one built in unless a folder is named, for development" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectEqualStrings("", (try parse(&arena, "dracma:\n  server:\n    http:\n      port: 5000\n")).web.directory);
    const found = try parse(&arena, "dracma:\n  server:\n    web:\n      directory: module/dracma/src/web\n");
    try std.testing.expectEqualStrings("module/dracma/src/web", found.web.directory);
}

test "the client reads the server it calls, as http://host:port" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const found = try parse(&arena,
        \\dracma:
        \\  client:
        \\    api: http://api.local:5000/
        \\    timeout_ms: 2000
    );
    try std.testing.expectEqualStrings("http://api.local:5000/", found.client.api);
    try std.testing.expectEqual(2000, found.client.timeout_ms);
    const where = try config.endpoint(found.client.api);
    try std.testing.expectEqualStrings("api.local", where.host);
    try std.testing.expectEqual(5000, where.port);
    try std.testing.expectEqual(80, (try config.endpoint("HTTP://api")).port);
    const address = try config.endpoint("http://[::1]:5000/");
    try std.testing.expectEqualStrings("::1", address.host);
    try std.testing.expectEqual(5000, address.port);
    try std.testing.expectEqual(80, (try config.endpoint("http://[2001:db8::7]")).port);
    const broken = [_][]const u8{ "http://[::1", "http://[db]:80", "http://[::1]5000", "http://[::1]:0", "http://::1", "http://::1:5000" };
    for (broken) |api| try std.testing.expectError(error.InvalidSetting, config.endpoint(api));
    const refused = [_][]const u8{ "https://api:5000", "api:5000", "http://", "http://api:x", "http://api:0", "http://api/v1", "http://a b:1", "http://:80" };
    for (refused) |api| try std.testing.expectError(error.InvalidSetting, config.endpoint(api));
    try std.testing.expectEqualStrings("", (try parse(&arena, "dracma: {}")).client.api);
}

test "the administrators and how long their mode lasts; none and 15 minutes by default" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const none = try parse(&arena, "dracma:\n  mode: server\n");
    try std.testing.expectEqual(0, none.admin.cpfs.len);
    try std.testing.expectEqualStrings("", none.admin.password);
    const initial = try parse(&arena, "dracma:\n  admin:\n    password: \"segredo 123\"\n");
    try std.testing.expectEqualStrings("segredo 123", initial.admin.password);
    try std.testing.expectEqual(900_000, none.admin.sudo_ms);
    const found = try parse(&arena,
        \\dracma:
        \\  admin:
        \\    cpfs: ["529.982.247-25", "11144477735"]
        \\    sudo_ms: 60000
    );
    try std.testing.expectEqual(2, found.admin.cpfs.len);
    try std.testing.expectEqualStrings("11144477735", found.admin.cpfs[1]);
    try std.testing.expectEqual(60_000, found.admin.sudo_ms);
    try std.testing.expectEqual(0, (try parse(&arena, "dracma:\n  admin:\n    cpfs: []\n")).admin.cpfs.len);
    try std.testing.expectError(error.InvalidSetting, parse(&arena, "dracma:\n  admin:\n    cpfs: bruno\n"));
    try std.testing.expectError(error.InvalidSetting, parse(&arena, "dracma:\n  admin:\n    cpfs: [1]\n"));
}
