//! Opening a document, and reading its objects.
const std = @import("std");

const Budget = @import("pdf/budget/types.zig").Budget;
const types = @import("pdf/document/types.zig");
const File = types.File;
const Holder = types.Holder;
const Error = @import("pdf/encryption/types.zig").Error;
const objects = @import("pdf/object/types.zig");
const Dict = objects.Dict;
const Parser = objects.Parser;
const Ref = objects.Ref;
const Value = objects.Value;

/// Scope of the log lines of this file.
const module_name: []const u8 = "commons.pdf.document";

/// Everything read lives in the arena of `budget`, and is spent from it.
pub fn open(budget: *Budget, bytes: []const u8, password: []const u8) Error!File {
    const logger = @import("logger.zig");
    logger.trace(module_name, "file opening ({d} bytes)", .{bytes.len});
    const a = budget.allocator();
    const xref = @import("pdf/xref/xref.zig");
    var file: File = .{ .a = a, .budget = budget, .bytes = bytes, .table = try xref.read(budget, bytes) };
    const trailer = file.table.trailer;
    if (trailer.get("Encrypt") == .null) return file;
    const dict = (try file.resolve(trailer.get("Encrypt"))).asDict();
    const id = trailer.get("ID").asArray();
    const first = if (id.len > 0) id[0].asString() else "";

    const handler = @import("pdf/encryption/handler.zig");
    file.cipher = try handler.open(a, dict, first, password);
    // What was read to open is read again, now decrypted.
    file.cache.clearRetainingCapacity();
    file.holders.clearRetainingCapacity();
    return file;
}

/// The object a reference points to; any other value is itself.
pub fn resolve(self: *File, value: Value) Error!Value {
    const ref = switch (value) {
        .ref => |ref| ref,
        else => return value,
    };
    if (self.cache.get(ref.number)) |found| return found;
    const entry = self.table.entries.get(ref.number) orelse return .null;
    if (self.depth >= 16) return error.Unreadable;
    self.depth += 1;
    defer self.depth -= 1;
    const found = switch (entry) {
        .offset => |offset| try load(self, offset),
        .packed_in => |place| try unpack(self, place),
    };
    try self.cache.put(self.a, ref.number, found);
    return found;
}

/// The value of `key`, resolved.
pub fn get(self: *File, dict: Dict, key: []const u8) Error!Value {
    try self.budget.spend(dict.entries.len);
    return self.resolve(dict.get(key));
}

/// The content of a stream, decoded.
pub fn content(self: *File, value: Value) Error![]const u8 {
    const stream = switch (try self.resolve(value)) {
        .stream => |stream| stream,
        else => return error.Unreadable,
    };

    const filter = @import("pdf/filter/filter.zig");
    return filter.decode(self.budget, stream.dict, stream.raw);
}

/// `n g obj value`, and the stream that may follow.
fn load(self: *File, offset: usize) Error!Value {
    if (offset >= self.bytes.len) return error.Unreadable;
    var parser: Parser = .{ .a = self.a, .bytes = self.bytes, .pos = offset };
    const number = (try parser.value()).asIndex();
    const generation = (try parser.value()).asIndex();
    if (!parser.take("obj")) return error.Unreadable;
    const ref: Ref = .{ .number = @intCast(number), .generation = @truncate(generation) };
    const value = try decrypted(self, ref, try parser.value());
    // Many entries may point to the same long object.
    try self.budget.spend(parser.pos - offset);
    if (value != .dict or !parser.take("stream")) return value;
    var raw = try streamBytes(self, value.dict, parser.pos);
    if (self.cipher) |cipher| raw = try cipher.decrypt(self.a, ref, raw);
    return .{ .stream = .{ .dict = value.dict, .raw = raw } };
}

fn streamBytes(self: *File, dict: Dict, after: usize) Error![]const u8 {
    var start = after;
    if (std.mem.startsWith(u8, self.bytes[start..], "\r")) start += 1;
    if (std.mem.startsWith(u8, self.bytes[start..], "\n")) start += 1;
    const length = (try self.get(dict, "Length")).asIndex();
    if (length > self.bytes.len - start) return error.Unreadable;
    return self.bytes[start..][0..length];
}

/// The strings of the value, decrypted.
fn decrypted(self: *File, ref: Ref, value: Value) Error!Value {
    const cipher = self.cipher orelse return value;
    switch (value) {
        .string => |string| return .{ .string = try cipher.decrypt(self.a, ref, string) },
        .array => |array| {
            const result = try self.a.dupe(Value, array);
            for (result) |*item| item.* = try decrypted(self, ref, item.*);
            return .{ .array = result };
        },
        .dict => |dict| {
            const result = try self.a.dupe(objects.Entry, dict.entries);
            for (result) |*entry| entry.value = try decrypted(self, ref, entry.value);
            return .{ .dict = .{ .entries = result } };
        },
        else => return value,
    }
}

/// An object of an object stream, which was decrypted as a whole.
fn unpack(self: *File, place: @import("pdf/xref/types.zig").Packed) Error!Value {
    const holder = try holderOf(self, place.stream);
    if (place.index >= holder.starts.len) return error.Unreadable;
    const start = holder.starts[place.index];
    if (start > holder.data.len) return error.Unreadable;
    var parser: Parser = .{ .a = self.a, .bytes = holder.data, .pos = start };
    const value = try parser.value();
    try self.budget.spend(parser.pos - start);
    return value;
}

fn holderOf(self: *File, number: u32) Error!Holder {
    if (self.holders.get(number)) |found| return found;
    const stream = try self.resolve(.{ .ref = .{ .number = number } });
    const data = try self.content(stream);
    const first = (try self.get(stream.asDict(), "First")).asIndex();
    const count = (try self.get(stream.asDict(), "N")).asIndex();
    if (first > data.len) return error.Unreadable;
    var header: Parser = .{ .a = self.a, .bytes = data[0..first] };
    var starts: std.ArrayList(usize) = .empty;
    while (starts.items.len < count and !header.done()) {
        _ = try header.value();
        try starts.append(self.a, first + (try header.value()).asIndex());
    }
    const holder: Holder = .{ .data = data, .starts = starts.items };
    try self.holders.put(self.a, number, holder);
    return holder;
}
