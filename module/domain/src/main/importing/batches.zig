//! The documents read and not yet confirmed, in memory.
const std = @import("std");
const ids = @import("id.zig");
const refusals = @import("refusal.zig");
const documents = @import("importing/document.zig");
const Allocator = std.mem.Allocator;
const Id = ids.Id;
const Document = documents.Document;

pub const Batches = struct {
    map: std.array_hash_map.Auto(Id, Document) = .empty,

    /// The document is not copied: what it borrows has to live as long as the batch.
    pub fn put(self: *Batches, gpa: Allocator, id: Id, document: Document) Allocator.Error!void {
        try self.map.put(gpa, id, document);
    }

    pub fn get(self: *const Batches, id: Id) refusals.Outcome(Document) {
        const found = self.map.get(id) orelse return .{ .refused = .notFound("import.batch.gone") };
        return .{ .done = found };
    }

    pub fn remove(self: *Batches, id: Id) void {
        _ = self.map.orderedRemove(id);
    }

    pub fn deinit(self: *Batches, gpa: Allocator) void {
        self.map.deinit(gpa);
    }
};
