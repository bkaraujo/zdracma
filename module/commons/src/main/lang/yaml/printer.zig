//! Document events as YAML text, the methods of `Printer`: block style, indented by two; empty ones as `{}` and `[]`; text
//! is quoted only when plain would read as something else (`scalars.needsQuotes`).
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("lang/yaml/types.zig");
const Frame = types.Frame;
const Printer = types.Printer;
const serializer = @import("serializer.zig");

pub fn init(a: Allocator) Printer {
    return .{ .out = .{ .a = a } };
}

/// The text of the document, with a final line break; owned by the caller.
pub fn text(self: *Printer) Allocator.Error![]u8 {
    if (self.out.text.items.len > 0) try self.out.add("\n");
    return self.out.text.toOwnedSlice(self.out.a);
}

pub fn processor(self: *Printer) serializer.Processor {
    return .from(self);
}

pub fn startMap(self: *Printer) serializer.Error!void {
    try begin(self, false);
}

pub fn startList(self: *Printer) serializer.Error!void {
    try begin(self, true);
}

pub fn key(self: *Printer, name: []const u8) serializer.Error!void {
    const frame = try top(self);
    if (frame.is_list or frame.awaiting) return error.OutOfOrder;
    try wake(self, frame);
    try prefix(self, frame.column);
    try quote(self, name);
    try self.out.add(":");
    frame.count += 1;
    frame.awaiting = true;
}

pub fn endMap(self: *Printer) serializer.Error!void {
    try end(self, false);
}

pub fn endList(self: *Printer) serializer.Error!void {
    try end(self, true);
}

pub fn scalar(self: *Printer, value: serializer.Scalar) serializer.Error!void {
    try place(self);
    switch (value) {
        .null => try self.out.add("null"),
        .boolean => |b| try self.out.add(if (b) "true" else "false"),
        .int => |i| try self.out.print("{d}", .{i}),
        .float => |f| try float(self, f),
        .string => |s| try quote(self, s),
    }
}

fn float(self: *Printer, f: f64) serializer.Error!void {
    if (std.math.isNan(f)) return self.out.add(".nan");
    if (std.math.isInf(f)) return self.out.add(if (f > 0) ".inf" else "-.inf");
    const digits = try std.fmt.allocPrint(self.out.a, "{d}", .{f});
    try self.out.add(digits);
    if (std.mem.indexOfAny(u8, digits, ".e") == null) try self.out.add(".0");
}

fn top(self: *Printer) serializer.Error!*Frame {
    if (self.frames.items.len == 0) return error.OutOfOrder;
    return &self.frames.items[self.frames.items.len - 1];
}

/// Opens a container as the next value of the document, of the map (after its key) or of the list.
fn begin(self: *Printer, is_list: bool) serializer.Error!void {
    const parent: ?*Frame = if (self.frames.items.len > 0) try top(self) else null;
    var frame: Frame = .{ .is_list = is_list, .column = 0, .lead = .root };
    if (parent) |holder| {
        if (!holder.is_list and !holder.awaiting) return error.OutOfOrder;
        frame = .{ .is_list = is_list, .column = holder.column + 2, .lead = .after_key };
        if (holder.is_list) {
            try wake(self, holder);
            holder.count += 1;
            frame.lead = .dash;
            frame.dash_column = holder.column;
        }
        holder.awaiting = false;
    } else if (self.started) return error.OutOfOrder;
    self.started = true;
    try self.frames.append(self.out.a, frame);
}

fn end(self: *Printer, is_list: bool) serializer.Error!void {
    const frame = try top(self);
    if (frame.is_list != is_list or frame.awaiting) return error.OutOfOrder;
    const done = frame.*;
    _ = self.frames.pop();
    if (done.count > 0) return;
    try lead(self, done);
    try self.out.add(if (is_list) "[]" else "{}");
}

/// Where a scalar goes: after its key, or as the next item of a list, or alone.
fn place(self: *Printer) serializer.Error!void {
    if (self.frames.items.len == 0) {
        if (self.started) return error.OutOfOrder;
        self.started = true;
        return;
    }
    const frame = try top(self);
    if (!frame.is_list) {
        if (!frame.awaiting) return error.OutOfOrder;
        frame.awaiting = false;
        return self.out.add(" ");
    }
    try wake(self, frame);
    try prefix(self, frame.column);
    try self.out.add("- ");
    frame.count += 1;
}

/// What an empty container writes where its first child would have gone.
fn lead(self: *Printer, frame: Frame) serializer.Error!void {
    switch (frame.lead) {
        .root => {},
        .after_key => try self.out.add(" "),
        .dash => {
            try prefix(self, frame.dash_column);
            try self.out.add("- ");
        },
    }
}

/// Before the first child of a container: the line break (or `- `) that opens it.
fn wake(self: *Printer, frame: *Frame) serializer.Error!void {
    if (frame.woken) return;
    frame.woken = true;
    switch (frame.lead) {
        .root => {},
        .after_key => self.fresh = false,
        .dash => {
            try prefix(self, frame.dash_column);
            try self.out.add("- ");
            self.fresh = true;
        },
    }
}

/// The line break and indentation before a child, unless the cursor is already there.
fn prefix(self: *Printer, column: usize) serializer.Error!void {
    if (self.fresh or self.out.text.items.len == 0) {
        self.fresh = false;
        return;
    }
    try self.out.text.append(self.out.a, '\n');
    try self.out.text.appendNTimes(self.out.a, ' ', column);
}

fn quote(self: *Printer, value: []const u8) serializer.Error!void {
    const scalars = @import("lang/yaml/scalar.zig");
    if (!scalars.needsQuotes(value)) return self.out.add(value);
    try self.out.add("\"");
    for (value) |c| switch (c) {
        '"' => try self.out.add("\\\""),
        '\\' => try self.out.add("\\\\"),
        '\n' => try self.out.add("\\n"),
        '\r' => try self.out.add("\\r"),
        '\t' => try self.out.add("\\t"),
        0...8, 11, 12, 14...31, 127 => try self.out.print("\\x{x:0>2}", .{c}),
        else => try self.out.text.append(self.out.a, c),
    };
    try self.out.add("\"");
}
