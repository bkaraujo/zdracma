//! The types of `importing/layout/btg_invoice`. The functions are in the other files of the directory; a type names the
//! ones that are its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const date = @import("commons/time.zig").date;
const documents = @import("domain/importing.zig").document;
const btg_invoice = @import("infrastructure/importing/layout/btg_invoice/btg_invoice.zig");

/// A purchase in dollars, without its value: the one in reais comes in the line of the conversion.
const Foreign = struct { date: date.Date, name: []const u8 };

/// The entries of the detail read so far, a purchase as a negative amount; the list lives in the arena `a`.
pub const Entries = struct {
    a: Allocator,
    closing: date.Date,
    list: std.ArrayList(documents.ParsedLine) = .empty,
    /// A purchase in dollars waiting for its value in reais.
    waiting: ?Foreign = null,

    pub const read = btg_invoice.read;
};

/// The days of the purchases of the invoice, both included.
pub const Period = struct { from: date.Date, closing: date.Date };
