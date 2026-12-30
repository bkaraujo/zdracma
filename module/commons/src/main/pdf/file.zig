//! A document open: where each object is, and reading them.
const std = @import("std");
const Allocator = std.mem.Allocator;

const Budget = @import("pdf/budget.zig").Budget;
const crypt = @import("pdf/crypt.zig");
pub const Error = crypt.Error;
const Font = @import("pdf/font.zig").Font;
const objects = @import("pdf/object.zig");
const Dict = objects.Dict;
const Parser = objects.Parser;
const Ref = objects.Ref;
const Value = objects.Value;
const xref = @import("pdf/xref.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "commons.pdf";

/// An object stream, decoded once for all of its objects: where each one starts, from `data`.
const Holder = struct { data: []const u8, starts: []const usize };

/// An open document. `bytes` is the whole file, which has to live as long as it; `cipher` is null when the document is
/// not encrypted; `cache` has the objects already read, by number.
pub const File = struct {
    /// That of `budget`.
    a: Allocator,
    budget: *Budget,
    bytes: []const u8,
    table: xref.Table,
    cipher: ?crypt.Cipher = null,
    cache: std.array_hash_map.Auto(u32, Value) = .empty,
    holders: std.array_hash_map.Auto(u32, Holder) = .empty,
    /// Those already loaded, by the number of the object.
    fonts: std.array_hash_map.Auto(u32, *const Font) = .empty,
    /// References under way: a cycle is not a document.
    depth: u8 = 0,

    /// Everything read lives in the arena of `budget`, and is spent from it.
    pub fn open(budget: *Budget, bytes: []const u8, password: []const u8) Error!File {
        const logger = @import("logger.zig");
        logger.trace(module_name, "file opening ({d} bytes)", .{bytes.len});
        const a = budget.allocator();
        var file: File = .{ .a = a, .budget = budget, .bytes = bytes, .table = try xref.read(budget, bytes) };
        const trailer = file.table.trailer;
        if (trailer.get("Encrypt") == .null) return file;
        const dict = (try file.resolve(trailer.get("Encrypt"))).asDict();
        const id = trailer.get("ID").asArray();
        const first = if (id.len > 0) id[0].asString() else "";
        file.cipher = try crypt.open(a, dict, first, password);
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
            .offset => |offset| try self.load(offset),
            .packed_in => |place| try self.unpack(place),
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

        const filter = @import("pdf/filter.zig");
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
        const value = try self.decrypted(ref, try parser.value());
        // Many entries may point to the same long object.
        try self.budget.spend(parser.pos - offset);
        if (value != .dict or !parser.take("stream")) return value;
        var raw = try self.streamBytes(value.dict, parser.pos);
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
                for (result) |*item| item.* = try self.decrypted(ref, item.*);
                return .{ .array = result };
            },
            .dict => |dict| {
                const result = try self.a.dupe(objects.Entry, dict.entries);
                for (result) |*entry| entry.value = try self.decrypted(ref, entry.value);
                return .{ .dict = .{ .entries = result } };
            },
            else => return value,
        }
    }

    /// An object of an object stream, which was decrypted as a whole.
    fn unpack(self: *File, place: xref.Packed) Error!Value {
        const holder = try self.holderOf(place.stream);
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
};
