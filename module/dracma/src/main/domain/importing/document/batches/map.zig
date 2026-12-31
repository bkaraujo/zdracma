//! The documents waiting for confirmation.
const std = @import("std");
const Allocator = std.mem.Allocator;

const documents = @import("domain/importing/document.zig");
const Document = documents.Document;
const types = @import("domain/importing/document/batches/types.zig");
const Batches = types.Batches;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const refusals = @import("domain/shared.zig").refusal;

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
