//! The types of `importing/layout/santander_invoice`. The functions are in the other files of the directory; a type
//! names the ones that are its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const date = @import("commons/time.zig").date;
const documents = @import("domain/importing.zig").document;
const santander_invoice = @import("infrastructure/importing/layout/santander_invoice/santander_invoice.zig");

/// The entries of the detail read so far, a purchase as a negative amount; the list lives in the arena `a`.
pub const Entries = struct {
    a: Allocator,
    closing: date.Date,
    list: std.ArrayList(documents.ParsedLine) = .empty,

    pub const read = santander_invoice.read;
};
