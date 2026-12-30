//! Writes XML: the methods of `Printer`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("lang/xml/types.zig");
const Printer = types.Printer;
const serializer = @import("serializer.zig");

pub fn init(a: Allocator, root: []const u8, pretty: bool) Printer {
    return .{ .out = .{ .a = a }, .root = root, .pretty = pretty };
}

pub fn text(self: *Printer) Allocator.Error![]u8 {
    return self.out.text.toOwnedSlice(self.out.a);
}

pub fn processor(self: *Printer) serializer.Processor {
    return .from(self);
}

pub fn startMap(self: *Printer) serializer.Error!void {
    const name = try target(self);
    try open(self, name);
    try self.frames.append(self.out.a, .{ .name = name, .is_list = false });
}

pub fn key(self: *Printer, name: []const u8) serializer.Error!void {
    const names = @import("lang/xml/names.zig");
    if (!names.validName(name)) return error.InvalidName;
    const frame = try top(self);
    if (frame.is_list or frame.key != null) return error.OutOfOrder;
    frame.key = name;
}

pub fn endMap(self: *Printer) serializer.Error!void {
    const frame = try top(self);
    if (frame.is_list or frame.key != null) return error.OutOfOrder;
    try close(self, frame.name, frame.count);
}

pub fn startList(self: *Printer) serializer.Error!void {
    const wrapped = self.frames.items.len == 0 or self.frames.items[self.frames.items.len - 1].is_list;
    const name = try target(self);
    if (!wrapped) return self.frames.append(self.out.a, .{ .name = name, .is_list = true });
    try open(self, name);
    try self.frames.append(self.out.a, .{ .name = "item", .is_list = true, .wrapper = name });
}

pub fn endList(self: *Printer) serializer.Error!void {
    const frame = try top(self);
    if (!frame.is_list) return error.OutOfOrder;
    if (frame.wrapper) |wrapper| return close(self, wrapper, frame.count);
    const count = frame.count;
    _ = self.frames.pop();
    // A list with no item writes nothing, and its key does not count as a child.
    if (count == 0) self.frames.items[self.frames.items.len - 1].count -= 1;
}

pub fn scalar(self: *Printer, value: serializer.Scalar) serializer.Error!void {
    const name = try target(self);
    try line(self);
    switch (value) {
        .null => try self.out.print("<{s}/>", .{name}),
        .string => |s| try leaf(self, name, s),
        .boolean => |b| try leaf(self, name, if (b) "true" else "false"),
        .int => |i| try number(self, name, "{d}", i),
        .float => |f| try number(self, name, "{d}", f),
    }
}

fn number(self: *Printer, name: []const u8, comptime format: []const u8, value: anytype) serializer.Error!void {
    try self.out.print("<{s}>" ++ format ++ "</{s}>", .{ name, value, name });
}

fn leaf(self: *Printer, name: []const u8, value: []const u8) serializer.Error!void {
    try self.out.print("<{s}>", .{name});
    for (value) |c| switch (c) {
        '&' => try self.out.add("&amp;"),
        '<' => try self.out.add("&lt;"),
        '>' => try self.out.add("&gt;"),
        else => try self.out.text.append(self.out.a, c),
    };
    try self.out.print("</{s}>", .{name});
}

fn top(self: *Printer) serializer.Error!*types.Frame {
    if (self.frames.items.len == 0) return error.OutOfOrder;
    return &self.frames.items[self.frames.items.len - 1];
}

/// The element name of the next value, counting it as a child of the open container.
fn target(self: *Printer) serializer.Error![]const u8 {
    if (self.frames.items.len == 0) {
        if (self.started) return error.OutOfOrder;
        self.started = true;
        return self.root;
    }
    const top_frame = try top(self);
    if (!top_frame.is_list) {
        const name = top_frame.key orelse return error.OutOfOrder;
        top_frame.key = null;
        top_frame.count += 1;
        return name;
    }
    top_frame.count += 1;
    // The items of a list with no wrapper are children of the map that holds the list.
    if (top_frame.wrapper == null) self.frames.items[self.frames.items.len - 2].count += 1;
    return top_frame.name;
}

fn open(self: *Printer, name: []const u8) serializer.Error!void {
    try line(self);
    try self.out.print("<{s}>", .{name});
}

/// Pops the open container: `<x/>` when nothing was written inside, else `</x>` on its own line.
fn close(self: *Printer, name: []const u8, count: usize) serializer.Error!void {
    _ = self.frames.pop();
    if (count == 0) {
        self.out.text.items[self.out.text.items.len - 1] = '/';
        return self.out.add(">");
    }
    try line(self);
    try self.out.print("</{s}>", .{name});
}

fn depth(self: *const Printer) usize {
    var elements: usize = 0;
    for (self.frames.items) |frame| elements += @intFromBool(!frame.is_list or frame.wrapper != null);
    return elements;
}

fn line(self: *Printer) serializer.Error!void {
    if (self.pretty and self.out.text.items.len > 0) try self.out.line(depth(self), "  ");
}
