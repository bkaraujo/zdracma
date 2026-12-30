//! The canonical binary of an event: the same event gives the same bytes. Little-endian; version, tag, header, payload.
//! A structure is its fields in order; a date, days since 1970 in an `i32`; text and lists, a `u16` length; an
//! optional, a `u8` 0 or 1 before the value.
const std = @import("std");
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;

const events = @import("domain/replication/event.zig");
const Event = events.Event;
const Payload = events.Payload;
const hlcs = @import("domain/replication/hlc.zig");
const date = @import("domain/shared/date.zig");
const ids = @import("domain/shared/id.zig");

/// The first byte of every event written; one with another is `error.UnknownVersion`.
pub const version = 1;
/// The longest text: 500 characters of four bytes.
pub const text_max = 2000;

/// Why the bytes are no event: `Truncated` when they end too soon, `Trailing` when some are left over, `Invalid` for a
/// value out of what its type takes.
pub const DecodeError = error{ UnknownVersion, UnknownEvent, Truncated, Trailing, Invalid } || Allocator.Error;
/// `Invalid` is a text longer than `text_max`, or a list whose length does not fit in a `u16`.
pub const EncodeError = error{Invalid} || Writer.Error;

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

/// Reads the values in order: `rest` is what was not read yet, and the lists are allocated in `scratch`.
const Decoder = struct {
    rest: []const u8,
    scratch: Allocator,

    fn take(self: *Decoder, size: usize) DecodeError![]const u8 {
        if (size > self.rest.len) return error.Truncated;
        const result = self.rest[0..size];
        self.rest = self.rest[size..];
        return result;
    }

    fn int(self: *Decoder, comptime T: type) DecodeError!T {
        return std.mem.readInt(T, (try self.take(@sizeOf(T)))[0..@sizeOf(T)], .little);
    }

    fn read(self: *Decoder, comptime T: type) DecodeError!T {
        if (T == date.Date) return self.day();
        if (T == []const u8) return self.text();
        return switch (@typeInfo(T)) {
            .int => self.int(T),
            .bool => self.boolean(),
            .@"enum" => std.enums.fromInt(T, try self.int(u8)) orelse return error.Invalid,
            .array => |info| self.array(info.len, info.child),
            .optional => |info| self.optional(info.child),
            .pointer => |info| self.list(info.child),
            .@"struct" => self.structure(T),
            else => @compileError("no decoding for " ++ @typeName(T)),
        };
    }

    fn structure(self: *Decoder, comptime T: type) DecodeError!T {
        const info = @typeInfo(T).@"struct";
        var result: T = undefined;
        inline for (info.field_names, info.field_types) |name, Field| {
            @field(result, name) = try self.read(Field);
        }
        return result;
    }

    fn array(self: *Decoder, comptime length: usize, comptime T: type) DecodeError![length]T {
        var result: [length]T = undefined;
        for (&result) |*item| item.* = try self.read(T);
        return result;
    }

    fn day(self: *Decoder) DecodeError!date.Date {
        const days = try self.int(i32);
        const first = comptime date.serial(.{ .year = 1, .month = 1, .day = 1 });
        const last = comptime date.serial(date.greatest);
        // The last installment of a purchase of the last day: once written, now refused, it is read as the last day.
        const reached = comptime date.serial(date.addMonths(date.greatest, @import("domain/ledger/installments.zig").max));
        if (days < first or days > reached) return error.Invalid;
        return date.fromSerial(@min(days, last));
    }

    fn text(self: *Decoder) DecodeError![]const u8 {
        const size = try self.int(u16);
        if (size > text_max) return error.Invalid;
        const result = try self.take(size);
        if (!std.unicode.utf8ValidateSlice(result)) return error.Invalid;
        return result;
    }

    fn boolean(self: *Decoder) DecodeError!bool {
        const byte = try self.int(u8);
        if (byte > 1) return error.Invalid;
        return byte == 1;
    }

    fn optional(self: *Decoder, comptime T: type) DecodeError!?T {
        return if (try self.boolean()) try self.read(T) else null;
    }

    fn list(self: *Decoder, comptime T: type) DecodeError![]const T {
        const result = try self.scratch.alloc(T, try self.int(u16));
        for (result) |*item| item.* = try self.read(T);
        return result;
    }
};
