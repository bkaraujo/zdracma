//! A browser for the tests of the web client, driven by WebDriver (the W3C protocol that chromedriver and geckodriver
//! speak) over plain HTTP/1.1, a blocking connection for each command: a session, a page, and scripts run in it. What the tests do on the page
//! (click, type, press a key) they do with scripts, which fire the same events a person would.
const std = @import("std");
const Allocator = std.mem.Allocator;

const Method = enum { get, post, delete };

/// Where the driver answers.
const Driver = struct { io: std.Io, address: std.Io.net.IpAddress };

pub const Browser = struct {
    gpa: Allocator,
    io: std.Io,
    driver: Driver,
    /// The id of the WebDriver session, in `gpa`.
    session: []const u8,
    /// Where the server under test answers: `http://127.0.0.1:<port>`, in `gpa`.
    origin: []const u8,

    /// A headless Chrome from the driver at `driver` (`host:port`), for the server on `port`.
    pub fn open(gpa: Allocator, io: std.Io, driver: []const u8, port: u16) !Browser {
        const colon = std.mem.findScalarLast(u8, driver, ':') orelse return error.InvalidDriver;
        const driver_port = try std.fmt.parseInt(u16, driver[colon + 1 ..], 10);
        const client: Driver = .{ .io = io, .address = try std.Io.net.IpAddress.parse(driver[0..colon], driver_port) };
        var arena = std.heap.ArenaAllocator.init(gpa);
        defer arena.deinit();
        const capabilities =
            \\{"capabilities":{"alwaysMatch":{"browserName":"chrome","goog:chromeOptions":{"args":[
            \\"--headless=new","--no-sandbox","--disable-gpu","--disable-dev-shm-usage","--window-size=1280,900"]}}}}
        ;
        const value = try call(&client, arena.allocator(), .post, "/session", capabilities);
        const id = value.object.get("sessionId") orelse return error.NoSession;
        const session = try gpa.dupe(u8, id.string);
        errdefer gpa.free(session);
        const origin = try std.fmt.allocPrint(gpa, "http://127.0.0.1:{d}", .{port});
        return .{ .gpa = gpa, .io = io, .driver = client, .session = session, .origin = origin };
    }

    pub fn close(self: *Browser) void {
        var arena = std.heap.ArenaAllocator.init(self.gpa);
        defer arena.deinit();
        const path = std.fmt.allocPrint(arena.allocator(), "/session/{s}", .{self.session}) catch "";
        _ = call(&self.driver, arena.allocator(), .delete, path, "") catch {};
        self.gpa.free(self.session);
        self.gpa.free(self.origin);
    }

    /// `script` runs on every page opened from now on, before the scripts of the page (chromedriver only).
    pub fn onEveryPage(self: *Browser, script: []const u8) !void {
        var arena = std.heap.ArenaAllocator.init(self.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        const command = .{ .cmd = "Page.addScriptToEvaluateOnNewDocument", .params = .{ .source = script } };
        const body = try std.json.Stringify.valueAlloc(a, command, .{});
        _ = try call(&self.driver, a, .post, try self.at(a, "/goog/cdp/execute"), body);
    }

    /// Opens `path` of the server, and waits for the page to have drawn its screen.
    pub fn go(self: *Browser, path: []const u8) !void {
        var arena = std.heap.ArenaAllocator.init(self.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        const url = try std.fmt.allocPrint(a, "{s}{s}", .{ self.origin, path });
        const body = try std.json.Stringify.valueAlloc(a, .{ .url = url }, .{});
        _ = try call(&self.driver, a, .post, try self.at(a, "/url"), body);
        self.wait("document.querySelector('#content[data-screen]') !== null") catch |err| {
            const state =
                \\return [location.href, document.readyState, typeof jQuery, typeof Wire, typeof Protobuf, typeof App,
                \\    typeof Shell, String(window.lastError), document.documentElement.outerHTML.slice(0, 400)].join(" | ");
            ;
            std.debug.print("page not drawn: {s}\n", .{self.text(a, state, .{}) catch "?"});
            return err;
        };
    }

    /// Runs `script` (the body of a function) in the page with `args`, and answers what it returns.
    pub fn run(self: *Browser, arena: Allocator, script: []const u8, args: anytype) !std.json.Value {
        const body = try std.json.Stringify.valueAlloc(arena, .{ .script = script, .args = args }, .{});
        return call(&self.driver, arena, .post, try self.at(arena, "/execute/sync"), body);
    }

    /// The text `script` returns, in `arena`.
    pub fn text(self: *Browser, arena: Allocator, script: []const u8, args: anytype) ![]const u8 {
        const value = try self.run(arena, script, args);
        return switch (value) {
            .string => |found| found,
            .null => "(null)",
            else => error.NotText,
        };
    }

    /// Waits for `condition`, a JavaScript expression, to be true; 10 seconds at most.
    pub fn wait(self: *Browser, condition: []const u8) !void {
        var kept = std.heap.ArenaAllocator.init(self.gpa);
        defer kept.deinit();
        const script = try std.fmt.allocPrint(kept.allocator(), "return Boolean({s});", .{condition});
        // Each try in its own arena: the script stays in `kept`.
        var arena = std.heap.ArenaAllocator.init(self.gpa);
        defer arena.deinit();
        for (0..200) |_| {
            _ = arena.reset(.retain_capacity);
            const value = self.run(arena.allocator(), script, .{}) catch |err| switch (err) {
                // The page is being replaced.
                error.Script => null,
                else => return err,
            };
            if (value) |found| {
                if (found == .bool and found.bool) return;
            }
            std.Io.sleep(self.io, .fromMilliseconds(50), .awake) catch {};
        }
        std.debug.print("waited in vain for: {s}\n", .{condition});
        return error.Timeout;
    }

    /// Clicks the element `selector` finds, waiting for it to be there.
    pub fn click(self: *Browser, selector: []const u8) !void {
        try self.waitSelector(selector);
        var arena = std.heap.ArenaAllocator.init(self.gpa);
        defer arena.deinit();
        _ = try self.run(arena.allocator(), "document.querySelector(arguments[0]).click();", .{selector});
    }

    /// Types `value` in the field `selector` finds, as if typed: its value, then the event `input`.
    pub fn fill(self: *Browser, selector: []const u8, value: []const u8) !void {
        try self.waitSelector(selector);
        var arena = std.heap.ArenaAllocator.init(self.gpa);
        defer arena.deinit();
        const script =
            \\const field = document.querySelector(arguments[0]);
            \\field.focus();
            \\field.value = arguments[1];
            \\field.dispatchEvent(new Event("input", {bubbles: true}));
        ;
        _ = try self.run(arena.allocator(), script, .{ selector, value });
    }

    /// Presses `key` on the element `selector` finds (the document when empty), with Alt when `alt`.
    pub fn press(self: *Browser, selector: []const u8, key: []const u8, alt: bool) !void {
        var arena = std.heap.ArenaAllocator.init(self.gpa);
        defer arena.deinit();
        const script =
            \\const target = arguments[0] ? document.querySelector(arguments[0]) : document;
            \\target.dispatchEvent(new KeyboardEvent("keydown", {key: arguments[1], altKey: arguments[2], bubbles: true, cancelable: true}));
        ;
        _ = try self.run(arena.allocator(), script, .{ selector, key, alt });
    }

    pub fn waitSelector(self: *Browser, selector: []const u8) !void {
        var arena = std.heap.ArenaAllocator.init(self.gpa);
        defer arena.deinit();
        try self.wait(try std.fmt.allocPrint(arena.allocator(), "document.querySelector({f})", .{std.json.fmt(selector, .{})}));
    }

    /// Waits for the text of `selector` to be `expected`, trimmed.
    pub fn waitText(self: *Browser, selector: []const u8, expected: []const u8) !void {
        var arena = std.heap.ArenaAllocator.init(self.gpa);
        defer arena.deinit();
        const condition = try std.fmt.allocPrint(arena.allocator(), "document.querySelector({f})?.textContent.trim() === {f}", .{
            std.json.fmt(selector, .{}), std.json.fmt(expected, .{}),
        });
        self.wait(condition) catch |err| {
            const shown = self.text(arena.allocator(), "return document.querySelector(arguments[0])?.textContent.trim() ?? null;", .{selector}) catch "?";
            std.debug.print("{s}: expected \"{s}\", shows \"{s}\"\n", .{ selector, expected, shown });
            const page = "return document.querySelector('#content').innerText.slice(0, 600) + ' | ' + String(window.lastError);";
            std.debug.print("the page shows: {s}\n", .{self.text(arena.allocator(), page, .{}) catch "?"});
            return err;
        };
    }

    fn at(self: *const Browser, arena: Allocator, rest: []const u8) ![]const u8 {
        return std.fmt.allocPrint(arena, "/session/{s}{s}", .{ self.session, rest });
    }
};

/// A command of WebDriver: the `value` of its answer, or `error.Script` with what the driver said.
fn call(driver: *const Driver, arena: Allocator, method: Method, path: []const u8, body: []const u8) !std.json.Value {
    const status, const answer = try exchange(driver, arena, method, path, body);
    const parsed = std.json.parseFromSliceLeaky(std.json.Value, arena, answer, .{}) catch {
        std.debug.print("webdriver {s} {s} answered {d}, not JSON: [{s}]\n", .{ @tagName(method), path, status, answer });
        return error.BadAnswer;
    };
    const value = parsed.object.get("value") orelse return error.BadAnswer;
    if (status >= 300) {
        const message = if (value == .object) value.object.get("message") else null;
        std.debug.print("webdriver {s} {s}: {s}\n", .{ @tagName(method), path, if (message) |found| found.string else answer });
        return error.Script;
    }
    return value;
}

/// One request on its own connection, which the driver closes after answering: the status and the body.
fn exchange(driver: *const Driver, arena: Allocator, method: Method, path: []const u8, body: []const u8) !struct { u16, []const u8 } {
    const io = driver.io;
    const stream = try driver.address.connect(io, .{ .mode = .stream });
    defer stream.close(io);
    var out_buffer: [4096]u8 = undefined;
    var out = stream.writer(io, &out_buffer);
    const name = switch (method) {
        .get => "GET",
        .post => "POST",
        .delete => "DELETE",
    };
    try out.interface.print("{s} {s} HTTP/1.1\r\nHost: localhost\r\nContent-Type: application/json; charset=utf-8\r\n" ++
        "Content-Length: {d}\r\nConnection: close\r\n\r\n", .{ name, path, body.len });
    try out.interface.writeAll(body);
    try out.interface.flush();
    var in_buffer: [64 * 1024]u8 = undefined;
    var in = stream.reader(io, &in_buffer);
    const reader = &in.interface;
    // The head, line by line, then exactly the body it announces: the driver may keep the connection open.
    const first = try reader.takeDelimiterInclusive('\n');
    if (first.len < 12 or !std.mem.startsWith(u8, first, "HTTP/1.")) return error.BadAnswer;
    const status = try std.fmt.parseInt(u16, first[9..12], 10);
    var length: ?usize = null;
    while (true) {
        const line = std.mem.trimEnd(u8, try reader.takeDelimiterInclusive('\n'), "\r\n");
        if (line.len == 0) break;
        const colon = std.mem.findScalar(u8, line, ':') orelse continue;
        if (!std.ascii.eqlIgnoreCase(std.mem.trim(u8, line[0..colon], " "), "content-length")) continue;
        length = try std.fmt.parseInt(usize, std.mem.trim(u8, line[colon + 1 ..], " \t"), 10);
    }
    const size = length orelse return .{ status, try reader.allocRemaining(arena, .limited(64 << 20)) };
    const rest = try arena.alloc(u8, size);
    try reader.readSliceAll(rest);
    return .{ status, rest };
}
