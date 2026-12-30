//! The path template of a route (`/orders/{id}`): literals and `{name}` segments, one segment each; a path with repeated
//! slashes matches none.
const std = @import("std");
const Allocator = std.mem.Allocator;

const http = @import("protocol/http.zig");
const types = @import("web/routing/types.zig");

/// Must start with `/`; `{name}` is `[A-Za-z][A-Za-z0-9]*` and appears once; braces anywhere else are refused.
pub fn validate(template: []const u8) types.TemplateError!void {
    if (template.len == 0 or template[0] != '/') return error.InvalidTemplate;
    var segments = std.mem.tokenizeScalar(u8, template, '/');
    while (segments.next()) |segment| try validateSegment(template, segment);
}

fn validateSegment(template: []const u8, segment: []const u8) types.TemplateError!void {
    const name = parameterName(segment) orelse {
        if (std.mem.findAny(u8, segment, "{}") != null) return error.InvalidTemplate;
        return;
    };
    if (!validName(name)) return error.InvalidTemplate;
    if (occurrences(template, name) > 1) return error.DuplicateParameter;
}

/// The `name` of a `{name}` segment.
fn parameterName(segment: []const u8) ?[]const u8 {
    if (segment.len < 2 or segment[0] != '{' or segment[segment.len - 1] != '}') return null;
    return segment[1 .. segment.len - 1];
}

fn validName(name: []const u8) bool {
    if (name.len == 0 or !std.ascii.isAlphabetic(name[0])) return false;
    for (name) |char| {
        if (!std.ascii.isAlphanumeric(char)) return false;
    }
    return true;
}

fn occurrences(template: []const u8, name: []const u8) usize {
    var count: usize = 0;
    var segments = std.mem.tokenizeScalar(u8, template, '/');
    while (segments.next()) |segment| {
        const found = parameterName(segment) orelse continue;
        if (std.mem.eql(u8, found, name)) count += 1;
    }
    return count;
}

/// The parameters `path` binds in `template`, or null when it does not match. A path with an empty segment (`//`)
/// matches nothing: a filter that compares the path as text must see the same route the router does.
pub fn capture(arena: Allocator, template: []const u8, path: []const u8) Allocator.Error!?[]const http.Param {
    if (std.mem.find(u8, path, "//") != null) return null;
    var params: std.ArrayList(http.Param) = .empty;
    var wanted = std.mem.tokenizeScalar(u8, template, '/');
    var actual = std.mem.tokenizeScalar(u8, path, '/');
    while (wanted.next()) |expected| {
        const given = actual.next() orelse return null;
        if (parameterName(expected)) |name| {
            try params.append(arena, .{ .name = name, .value = given });
        } else if (!std.mem.eql(u8, expected, given)) return null;
    }
    if (actual.next() != null) return null;
    return params.items;
}
