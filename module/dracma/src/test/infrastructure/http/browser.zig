//! A browser for the tests of the web client, driven by WebDriver (the W3C protocol that chromedriver and geckodriver
//! speak) over the HTTP client of `commons`: a session, a page, and scripts run in it. What the tests do on the page
//! (click, type, press a key) they do with scripts, which fire the same events a person would.
const std = @import("std");
const Allocator = std.mem.Allocator;

const http = @import("commons/protocol/http/client.zig");
const Method = @import("commons/protocol/http/method.zig").Method;

pub const Browser = struct {
    gpa: Allocator,
    io: std.Io,
    client: http.Client,
    /// The id of the WebDriver session, in `gpa`.
    session: []const u8,
    /// Where the server under test answers: `http://127.0.0.1:<port>`, in `gpa`.
    origin: []const u8,

    /// A headless Chrome from the driver at `driver` (`host:port`), for the server on `port`.
    pub fn open(gpa: Allocator, io: std.Io, driver: []const u8, port: u16) !Browser {
        const colon = std.mem.findScalarLast(u8, driver, ':') orelse return error.InvalidDriver;
        const driver_port = try std.fmt.parseInt(u16, driver[colon + 1 ..], 10);
        var client = http.Client.init(gpa, io, .{ .host = driver[0..colon], .port = driver_port, .protocol = .http1, .timeout_ms = 60_000 });
        errdefer client.deinit();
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
        return .{ .gpa = gpa, .io = io, .client = client, .session = session, .origin = origin };
    }

    pub fn close(self: *Browser) void {
        var arena = std.heap.ArenaAllocator.init(self.gpa);
        defer arena.deinit();
        const path = std.fmt.allocPrint(arena.allocator(), "/session/{s}", .{self.session}) catch "";
        _ = call(&self.client, arena.allocator(), .delete, path, "") catch {};
        self.client.deinit();
        self.gpa.free(self.session);
        self.gpa.free(self.origin);
    }

    /// Opens `path` of the server, and waits for the page to have drawn its screen.
    pub fn go(self: *Browser, path: []const u8) !void {
        var arena = std.heap.ArenaAllocator.init(self.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        const url = try std.fmt.allocPrint(a, "{s}{s}", .{ self.origin, path });
        const body = try std.json.Stringify.valueAlloc(a, .{ .url = url }, .{});
        _ = try call(&self.client, a, .post, try self.at(a, "/url"), body);
        try self.wait("document.querySelector('#content[data-screen]') !== null");
    }

    /// Runs `script` (the body of a function) in the page with `args`, and answers what it returns.
    pub fn run(self: *Browser, arena: Allocator, script: []const u8, args: anytype) !std.json.Value {
        const body = try std.json.Stringify.valueAlloc(arena, .{ .script = script, .args = args }, .{});
        return call(&self.client, arena, .post, try self.at(arena, "/execute/sync"), body);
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
        var arena = std.heap.ArenaAllocator.init(self.gpa);
        defer arena.deinit();
        const script = try std.fmt.allocPrint(arena.allocator(), "return Boolean({s});", .{condition});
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
            return err;
        };
    }

    fn at(self: *const Browser, arena: Allocator, rest: []const u8) ![]const u8 {
        return std.fmt.allocPrint(arena, "/session/{s}{s}", .{ self.session, rest });
    }
};

/// A command of WebDriver: the `value` of its answer, or `error.Script` with what the driver said.
fn call(client: *http.Client, arena: Allocator, method: Method, path: []const u8, body: []const u8) !std.json.Value {
    const headers = [_]@import("commons/protocol/http/headers.zig").Entry{.{ .name = "content-type", .value = "application/json; charset=utf-8" }};
    // A connection for each command: the driver's answers are small, and none is read after another's.
    defer client.drop();
    const reply = try client.send(arena, .{ .method = method, .path = path, .headers = &headers, .body = body });
    const parsed = std.json.parseFromSliceLeaky(std.json.Value, arena, reply.body, .{}) catch {
        std.debug.print("webdriver {s} {s} answered {d}, not JSON: [{s}]\n", .{ @tagName(method), path, @intFromEnum(reply.status), reply.body });
        return error.BadAnswer;
    };
    const value = parsed.object.get("value") orelse return error.BadAnswer;
    if (@intFromEnum(reply.status) >= 300) {
        const message = if (value == .object) value.object.get("message") else null;
        std.debug.print("webdriver {s} {s}: {s}\n", .{ @tagName(method), path, if (message) |found| found.string else reply.body });
        return error.Script;
    }
    return value;
}
