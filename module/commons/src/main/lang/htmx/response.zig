//! Writes the headers htmx reads: the methods of `Response`.
const std = @import("std");

const types = @import("lang/htmx/types.zig");
const Response = types.Response;
const ResponseError = types.ResponseError;
const serializer = @import("serializer.zig");

pub fn init(a: std.mem.Allocator) Response {
    return .{ .a = a };
}

/// A full navigation.
pub fn redirect(self: *Response, url: []const u8) ResponseError!void {
    try set(self, "HX-Redirect", url);
}

/// An AJAX navigation, no reload.
pub fn location(self: *Response, url: []const u8) ResponseError!void {
    try set(self, "HX-Location", url);
}

pub fn refresh(self: *Response) ResponseError!void {
    try set(self, "HX-Refresh", "true");
}

pub fn retarget(self: *Response, selector: []const u8) ResponseError!void {
    try set(self, "HX-Retarget", selector);
}

pub fn reselect(self: *Response, selector: []const u8) ResponseError!void {
    try set(self, "HX-Reselect", selector);
}

pub fn reswap(self: *Response, spec: types.SwapSpec) ResponseError!void {
    try set(self, "HX-Reswap", try spec.token(self.a));
}

pub fn pushUrl(self: *Response, url: []const u8) ResponseError!void {
    try set(self, "HX-Push-Url", url);
}

pub fn replaceUrl(self: *Response, url: []const u8) ResponseError!void {
    try set(self, "HX-Replace-Url", url);
}

pub fn noPushUrl(self: *Response) ResponseError!void {
    try set(self, "HX-Push-Url", "false");
}

pub fn noReplaceUrl(self: *Response) ResponseError!void {
    try set(self, "HX-Replace-Url", "false");
}

/// An event for the client, with no detail.
pub fn trigger(self: *Response, event: []const u8) ResponseError!void {
    try self.triggers.append(self.a, .{ .name = event, .detail = null });
}

/// An event with a detail: any value `serializer.emitValue` takes.
pub fn triggerWith(self: *Response, event: []const u8, detail: anytype) ResponseError!void {
    const value = try serializer.build(self.a, serializer.valueOf(detail), .replace);
    try self.triggers.append(self.a, .{ .name = event, .detail = value });
}

pub fn triggerAfterSwap(self: *Response, event: []const u8) ResponseError!void {
    try self.after_swap.append(self.a, .{ .name = event, .detail = null });
}

pub fn triggerAfterSettle(self: *Response, event: []const u8) ResponseError!void {
    try self.after_settle.append(self.a, .{ .name = event, .detail = null });
}

/// Every header written so far, with the `HX-Trigger*` ones made from the events.
pub fn finish(self: *Response) ResponseError![]const types.Header {
    try events(self, "HX-Trigger", self.triggers.items);
    try events(self, "HX-Trigger-After-Swap", self.after_swap.items);
    try events(self, "HX-Trigger-After-Settle", self.after_settle.items);
    return self.headers.items;
}

fn set(self: *Response, header_name: []const u8, text: []const u8) ResponseError!void {
    if (std.mem.indexOfAny(u8, text, "\r\n") != null) return error.InvalidValue;
    for (self.headers.items) |*existing| {
        if (!std.mem.eql(u8, existing.name, header_name)) continue;
        existing.value = text;
        return;
    }
    try self.headers.append(self.a, .{ .name = header_name, .value = text });
}

/// Names only: `a, b`. Any detail: a JSON object of event to detail (`""` for one without).
fn events(self: *Response, header_name: []const u8, list: []const types.Event) ResponseError!void {
    if (list.len == 0) return;
    const json = @import("lang/json.zig");
    var printer = json.Printer.init(self.a, false);
    const p = printer.processor();
    var names: std.ArrayList([]const u8) = .empty;
    var detailed = false;
    try p.startMap();
    for (list) |event| {
        try names.append(self.a, event.name);
        try p.key(event.name);
        if (event.detail) |detail| try serializer.emitTree(p, detail) else try p.scalar(.{ .string = "" });
        detailed = detailed or event.detail != null;
    }
    try p.endMap();
    try set(self, header_name, if (detailed) try printer.text() else try std.mem.join(self.a, ", ", names.items));
}
