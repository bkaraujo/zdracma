//! The dynamic table of HPACK (RFC 7541, 2.3.2), that the peer's encoder fills: the methods of `DynamicTable`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const hpack = @import("protocol/http2/hpack/hpack.zig");
const types = @import("protocol/http2/hpack/types.zig");
const DynamicTable = types.DynamicTable;
const Field = types.Field;

pub fn init(gpa: Allocator, limit: usize) DynamicTable {
    return .{ .gpa = gpa, .capacity = limit, .limit = limit };
}

pub fn deinit(self: *DynamicTable) void {
    while (self.entries.items.len > 0) evict(self);
    self.entries.deinit(self.gpa);
}

/// The entry `index` counted from the newest, 0 being the newest; null past the oldest.
pub fn get(self: *const DynamicTable, index: usize) ?Field {
    const items = self.entries.items;
    if (index >= items.len) return null;
    return items[items.len - 1 - index];
}

/// Adds `field`, evicting the oldest to make room; one larger than the capacity empties the table and is not kept.
pub fn add(self: *DynamicTable, field: Field) Allocator.Error!void {
    const needed = hpack.entrySize(field);
    while (self.entries.items.len > 0 and self.size + needed > self.capacity) evict(self);
    if (needed > self.capacity) return;
    const owned = try self.gpa.alloc(u8, field.name.len + field.value.len);
    errdefer self.gpa.free(owned);
    @memcpy(owned[0..field.name.len], field.name);
    @memcpy(owned[field.name.len..], field.value);
    try self.entries.append(self.gpa, .{ .name = owned[0..field.name.len], .value = owned[field.name.len..] });
    self.size += needed;
}

/// A size update of the encoder: evicts until the entries fit.
pub fn resize(self: *DynamicTable, capacity: usize) types.DecodeError!void {
    if (capacity > self.limit) return error.CompressionFailed;
    self.capacity = capacity;
    while (self.size > capacity) evict(self);
}

fn evict(self: *DynamicTable) void {
    const oldest = self.entries.orderedRemove(0);
    self.size -= hpack.entrySize(oldest);
    self.gpa.free(oldest.name.ptr[0 .. oldest.name.len + oldest.value.len]);
}
