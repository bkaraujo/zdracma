//! The attributes of HTML, with the name checked at compile time.
const names = @import("lang/html/names.zig");
const Attribute = @import("lang/html/types.zig").Attribute;

/// An attribute with a literal name, checked at compile time.
pub fn attr(comptime name: []const u8, value: []const u8) Attribute {
    if (comptime !names.isAttribute(name)) @compileError("invalid attribute name: " ++ name);
    return .{ .name = name, .value = value };
}

/// A boolean attribute with a literal name.
pub fn flag(comptime name: []const u8) Attribute {
    if (comptime !names.isAttribute(name)) @compileError("invalid attribute name: " ++ name);
    return .{ .name = name };
}

pub fn id(value: []const u8) Attribute {
    return attr("id", value);
}

pub fn cls(value: []const u8) Attribute {
    return attr("class", value);
}

pub fn href(value: []const u8) Attribute {
    return attr("href", value);
}

pub fn src(value: []const u8) Attribute {
    return attr("src", value);
}

pub fn named(text: []const u8) Attribute {
    return attr("name", text);
}

pub fn valued(text: []const u8) Attribute {
    return attr("value", text);
}

pub fn kind(text: []const u8) Attribute {
    return attr("type", text);
}

pub fn htmlFor(text: []const u8) Attribute {
    return attr("for", text);
}

pub fn tooltip(text: []const u8) Attribute {
    return attr("title", text);
}

pub fn lang(text: []const u8) Attribute {
    return attr("lang", text);
}

pub fn action(url: []const u8) Attribute {
    return attr("action", url);
}

pub fn method(text: []const u8) Attribute {
    return attr("method", text);
}

pub fn rel(text: []const u8) Attribute {
    return attr("rel", text);
}

pub fn placeholder(text: []const u8) Attribute {
    return attr("placeholder", text);
}

pub fn data(comptime suffix: []const u8, text: []const u8) Attribute {
    return attr("data-" ++ suffix, text);
}
