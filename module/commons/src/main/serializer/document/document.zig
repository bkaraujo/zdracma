//! The functions of `Document`, queried by dotted paths: `server.ports.0.number` — a numeric segment indexes a list, and a
//! key with dots in it (`br.commons`) is found as written. Immutable; it borrows its tree.
const std = @import("std");
const Allocator = std.mem.Allocator;

const binding = @import("serializer/document/binding.zig");
const scalars = @import("serializer/document/scalars.zig");
const types = @import("serializer/document/types.zig");
const trees = @import("serializer/tree/types.zig");

/// A document over a tree (the result of `parse`); null is an empty document.
pub fn of(root: ?trees.Value, policy: types.Policy) types.Document {
    return .{ .root = root, .policy = policy };
}

/// No document, an empty map or an empty list.
pub fn isEmpty(self: types.Document) bool {
    const value = self.root orelse return true;
    return switch (value) {
        .map => |entries| entries.len == 0,
        .list => |items| items.len == 0,
        else => false,
    };
}

/// The value at `path`; the empty path is the root.
pub fn find(self: types.Document, path: []const u8) ?trees.Value {
    const value = self.root orelse return null;
    return lookup(value, path);
}

/// Whether `path` exists (a null value counts).
pub fn contains(self: types.Document, path: []const u8) bool {
    return self.find(path) != null;
}

/// The part of the document at `path`, or null.
pub fn subtree(self: types.Document, path: []const u8) ?types.Document {
    const value = self.find(path) orelse return null;
    return .{ .root = value, .policy = self.policy };
}

/// The keys of the map at the top, as written.
pub fn keys(self: types.Document, a: Allocator) Allocator.Error![][]const u8 {
    const entries = switch (self.root orelse return &.{}) {
        .map => |m| m,
        else => return &.{},
    };
    const names = try a.alloc([]const u8, entries.len);
    for (entries, names) |entry, *slot| slot.* = entry.key;
    return names;
}

/// The items of the list at `path` as documents; empty when it is not a list.
pub fn list(self: types.Document, a: Allocator, path: []const u8) Allocator.Error![]types.Document {
    const items = switch (self.find(path) orelse return &.{}) {
        .list => |l| l,
        else => return &.{},
    };
    const docs = try a.alloc(types.Document, items.len);
    for (items, docs) |item, *slot| slot.* = .{ .root = item, .policy = self.policy };
    return docs;
}

/// The scalar at `path` as text; null when absent or null.
pub fn asString(self: types.Document, a: Allocator, path: []const u8) types.DocumentError!?[]const u8 {
    const value = self.find(path) orelse return null;
    if (value == .null) return null;
    return try scalars.text(a, value, self.policy);
}

/// An integer, or `default` when absent or null.
pub fn asInt(self: types.Document, comptime T: type, path: []const u8, default: T) types.DocumentError!T {
    const value = self.find(path) orelse return default;
    if (value == .null) return default;
    return scalars.int(T, value, self.policy);
}

pub fn asFloat(self: types.Document, comptime T: type, path: []const u8, default: T) types.DocumentError!T {
    const value = self.find(path) orelse return default;
    if (value == .null) return default;
    return scalars.float(T, value, self.policy);
}

pub fn asBool(self: types.Document, path: []const u8, default: bool) types.DocumentError!bool {
    const value = self.find(path) orelse return default;
    if (value == .null) return default;
    return scalars.boolean(value, self.policy);
}

/// An enum by its name; null when absent or not a name of `E`.
pub fn asEnum(self: types.Document, comptime E: type, a: Allocator, path: []const u8) types.DocumentError!?E {
    const name = try self.asString(a, path) orelse return null;
    return std.meta.stringToEnum(E, name);
}

/// The document as a `T` (see `binding`); `a` should be an arena.
pub fn as(self: types.Document, comptime T: type, a: Allocator) types.DocumentError!T {
    return binding.bind(T, a, self.root orelse .null, self.policy);
}

/// The value at `path` as a `T`; null when absent.
pub fn asAt(self: types.Document, comptime T: type, a: Allocator, path: []const u8) types.DocumentError!?T {
    const value = self.find(path) orelse return null;
    return try binding.bind(T, a, value, self.policy);
}

fn lookup(value: trees.Value, path: []const u8) ?trees.Value {
    if (path.len == 0) return value;
    return switch (value) {
        .map => |entries| lookupKey(entries, path),
        .list => |items| lookupIndex(items, path),
        else => null,
    };
}

/// A key may hold dots: the whole path, or a key followed by a dot and the rest.
fn lookupKey(entries: []const trees.Entry, path: []const u8) ?trees.Value {
    for (entries) |entry| {
        if (std.mem.eql(u8, entry.key, path)) return entry.value;
        const rest = std.mem.cutPrefix(u8, path, entry.key) orelse continue;
        if (rest.len == 0 or rest[0] != '.') continue;
        if (lookup(entry.value, rest[1..])) |found| return found;
    }
    return null;
}

fn lookupIndex(items: []const trees.Value, path: []const u8) ?trees.Value {
    const dot = std.mem.indexOfScalar(u8, path, '.') orelse path.len;
    const index = std.fmt.parseInt(usize, path[0..dot], 10) catch return null;
    if (index >= items.len) return null;
    return lookup(items[index], if (dot < path.len) path[dot + 1 ..] else "");
}
