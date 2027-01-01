//! The functions of `persistence/codec`; the types name the ones that are their methods.
const std = @import("std");
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;

const date = @import("commons/time.zig").date;
const events = @import("domain/replication.zig").event;
const Event = events.Event;
const Payload = events.Payload;
const ids = @import("domain/shared.zig").id;
const types = @import("infrastructure/persistence/codec/types.zig");
const DecodeError = types.DecodeError;
const Decoder = types.Decoder;
const EncodeError = types.EncodeError;

/// The first byte of every event written; one with another is `error.UnknownVersion`.
pub const version = 1;
/// The longest text: 500 characters of four bytes.
pub const text_max = 2000;

pub fn encode(w: *Writer, event: Event) EncodeError!void {
    try w.writeByte(version);
    try w.writeByte(@intFromEnum(event.payload));
    try write(w, ids.Id, event.header.id);
    try write(w, ids.Id, event.header.ledger);
    try write(w, ids.Id, event.header.device);
    try w.writeInt(u64, event.header.hlc.value(), .little);
    switch (event.payload) {
        inline else => |value| try write(w, @TypeOf(value), value),
    }
}

/// The text of the event borrows `bytes`; its lists are allocated in `scratch`, an arena.
pub fn decode(scratch: Allocator, bytes: []const u8) DecodeError!Event {
    var reader: Decoder = .{ .rest = bytes, .scratch = scratch };
    if (try reader.int(u8) != version) return error.UnknownVersion;
    const tag = std.enums.fromInt(std.meta.Tag(Payload), try reader.int(u8)) orelse return error.UnknownEvent;
    const header: events.Header = .{
        .id = try reader.read(ids.Id),
        .ledger = try reader.read(ids.Id),
        .device = try reader.read(ids.Id),
        .hlc = @bitCast(try reader.int(u64)),
    };
    const payload: Payload = switch (tag) {
        inline else => |known| @unionInit(Payload, @tagName(known), try reader.read(@FieldType(Payload, @tagName(known)))),
    };
    if (reader.rest.len != 0) return error.Trailing;
    return .{ .header = header, .payload = payload };
}

fn write(w: *Writer, comptime T: type, value: T) EncodeError!void {
    if (T == date.Date) return w.writeInt(i32, date.serial(value), .little);
    if (T == []const u8) return writeText(w, value);
    switch (@typeInfo(T)) {
        .int => try w.writeInt(T, value, .little),
        .bool => try w.writeByte(@intFromBool(value)),
        .@"enum" => try w.writeByte(@intFromEnum(value)),
        .array => |info| for (value) |item| try write(w, info.child, item),
        .optional => |info| try writeOptional(w, info.child, value),
        .pointer => |info| try writeList(w, info.child, value),
        .@"struct" => |info| inline for (info.field_names, info.field_types) |name, Field| try write(w, Field, @field(value, name)),
        else => @compileError("no encoding for " ++ @typeName(T)),
    }
}

fn writeText(w: *Writer, value: []const u8) EncodeError!void {
    if (value.len > text_max) return error.Invalid;
    try w.writeInt(u16, @intCast(value.len), .little);
    try w.writeAll(value);
}

fn writeOptional(w: *Writer, comptime T: type, value: ?T) EncodeError!void {
    if (value) |present| {
        try w.writeByte(1);
        try write(w, T, present);
    } else {
        try w.writeByte(0);
    }
}

fn writeList(w: *Writer, comptime T: type, value: []const T) EncodeError!void {
    const length = std.math.cast(u16, value.len) orelse return error.Invalid;
    try w.writeInt(u16, length, .little);
    for (value) |item| try write(w, T, item);
}

fn take(self: *Decoder, size: usize) DecodeError![]const u8 {
    if (size > self.rest.len) return error.Truncated;
    const result = self.rest[0..size];
    self.rest = self.rest[size..];
    return result;
}

pub fn int(self: *Decoder, comptime T: type) DecodeError!T {
    return std.mem.readInt(T, (try take(self, @sizeOf(T)))[0..@sizeOf(T)], .little);
}

pub fn read(self: *Decoder, comptime T: type) DecodeError!T {
    if (T == date.Date) return day(self);
    if (T == []const u8) return text(self);
    return switch (@typeInfo(T)) {
        .int => int(self, T),
        .bool => boolean(self),
        .@"enum" => std.enums.fromInt(T, try int(self, u8)) orelse return error.Invalid,
        .array => |info| array(self, info.len, info.child),
        .optional => |info| optional(self, info.child),
        .pointer => |info| list(self, info.child),
        .@"struct" => structure(self, T),
        else => @compileError("no decoding for " ++ @typeName(T)),
    };
}

fn structure(self: *Decoder, comptime T: type) DecodeError!T {
    const info = @typeInfo(T).@"struct";
    var result: T = undefined;
    inline for (info.field_names, info.field_types) |name, Field| {
        @field(result, name) = try read(self, Field);
    }
    return result;
}

fn array(self: *Decoder, comptime length: usize, comptime T: type) DecodeError![length]T {
    var result: [length]T = undefined;
    for (&result) |*item| item.* = try read(self, T);
    return result;
}

fn day(self: *Decoder) DecodeError!date.Date {
    const days = try int(self, i32);
    const first = comptime date.serial(.{ .year = 1, .month = 1, .day = 1 });
    const last = comptime date.serial(date.greatest);
    // The last installment of a purchase of the last day: once written, now refused, it is read as the last day.
    const reached = comptime date.serial(date.addMonths(date.greatest, @import("domain/ledger.zig").installment.max));
    if (days < first or days > reached) return error.Invalid;
    return date.fromSerial(@min(days, last));
}

fn text(self: *Decoder) DecodeError![]const u8 {
    const size = try int(self, u16);
    if (size > text_max) return error.Invalid;
    const result = try take(self, size);
    if (!std.unicode.utf8ValidateSlice(result)) return error.Invalid;
    return result;
}

fn boolean(self: *Decoder) DecodeError!bool {
    const byte = try int(self, u8);
    if (byte > 1) return error.Invalid;
    return byte == 1;
}

fn optional(self: *Decoder, comptime T: type) DecodeError!?T {
    return if (try boolean(self)) try read(self, T) else null;
}

fn list(self: *Decoder, comptime T: type) DecodeError![]const T {
    const result = try self.scratch.alloc(T, try int(self, u16));
    for (result) |*item| item.* = try read(self, T);
    return result;
}
