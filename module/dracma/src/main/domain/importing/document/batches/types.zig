//! The types of `importing/document/batches`.
const std = @import("std");

const documents = @import("domain/importing/document.zig");
const Document = documents.Document;
const map_of = @import("domain/importing/document/batches/map.zig");
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;

/// Each document read, by the id of its batch. Owns the map, not the documents.
pub const Batches = struct {
    map: std.array_hash_map.Auto(Id, Document) = .empty,

    pub const put = map_of.put;
    pub const get = map_of.get;
    pub const remove = map_of.remove;
    pub const deinit = map_of.deinit;
};
