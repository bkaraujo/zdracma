//! Writes JSON: the methods of `Printer`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const Printer = @import("lang/json/types.zig").Printer;
const serializer = @import("serializer.zig");

pub fn init(a: Allocator, pretty: bool) Printer {
    return .{ .out = .{ .a = a }, .pretty = pretty };
}

/// The text of the document; owned by the caller.
pub fn text(self: *Printer) Allocator.Error![]u8 {
    return self.out.text.toOwnedSlice(self.out.a);
}

pub fn processor(self: *Printer) serializer.Processor {
    return .from(self);
}

pub fn startMap(self: *Printer) serializer.Error!void {
    try open(self, '{');
}

pub fn key(self: *Printer, name: []const u8) serializer.Error!void {
    try next(self);
    try quote(self, name);
    try self.out.add(if (self.pretty) ": " else ":");
    self.after_key = true;
}

pub fn endMap(self: *Printer) serializer.Error!void {
    try close(self, '}');
}

pub fn startList(self: *Printer) serializer.Error!void {
    try open(self, '[');
}

pub fn endList(self: *Printer) serializer.Error!void {
    try close(self, ']');
}

pub fn scalar(self: *Printer, value: serializer.Scalar) serializer.Error!void {
    try position(self);
    switch (value) {
        .null => try self.out.add("null"),
        .boolean => |b| try self.out.add(if (b) "true" else "false"),
        .int => |i| try self.out.print("{d}", .{i}),
        .float => |f| try float(self, f),
        .string => |s| try quote(self, s),
    }
}

/// JSON has no `inf` or `nan`: they become null.
fn float(self: *Printer, f: f64) serializer.Error!void {
    if (std.math.isFinite(f)) try self.out.print("{d}", .{f}) else try self.out.add("null");
}

fn open(self: *Printer, bracket: u8) serializer.Error!void {
    try position(self);
    try self.out.text.append(self.out.a, bracket);
    try self.counts.append(self.out.a, 0);
}

fn close(self: *Printer, bracket: u8) serializer.Error!void {
    const count = self.counts.pop() orelse return error.OutOfOrder;
    if (count > 0) try newLine(self);
    try self.out.text.append(self.out.a, bracket);
}

/// Where a value goes: after its key, or as the next item of a list.
fn position(self: *Printer) serializer.Error!void {
    if (self.after_key) self.after_key = false else if (self.counts.items.len > 0) try next(self);
}

/// The separator and line before the next member or item of the open container.
fn next(self: *Printer) serializer.Error!void {
    if (self.counts.items.len == 0) return error.OutOfOrder;
    const count = &self.counts.items[self.counts.items.len - 1];
    if (count.* > 0) try self.out.add(",");
    count.* += 1;
    try newLine(self);
}

fn newLine(self: *Printer) serializer.Error!void {
    if (self.pretty) try self.out.line(self.counts.items.len, "  ");
}

fn quote(self: *Printer, value: []const u8) serializer.Error!void {
    try self.out.add("\"");
    for (value) |c| switch (c) {
        '"' => try self.out.add("\\\""),
        '\\' => try self.out.add("\\\\"),
        '\n' => try self.out.add("\\n"),
        '\r' => try self.out.add("\\r"),
        '\t' => try self.out.add("\\t"),
        0...8, 11, 12, 14...31 => try self.out.print("\\u{x:0>4}", .{c}),
        else => try self.out.text.append(self.out.a, c),
    };
    try self.out.add("\"");
}
