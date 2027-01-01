//! The types of `importing/layout/btg`. The functions are in `btg.zig`; a type names the ones that are its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const pdf = @import("commons/pdf.zig");
const documents = @import("domain/importing.zig").document;
const money = @import("domain/shared.zig").money;
const Money = money.Money;
const btgs = @import("infrastructure/importing/layout/btg/btg.zig");

/// The movements read so far, line by line; the list lives in the arena `a`.
pub const Movements = struct {
    a: Allocator,
    list: std.ArrayList(documents.ParsedLine) = .empty,
    /// The balance before the first movement, worked out at the first balance of a day; null until then.
    opening: ?Money = null,
    balance: Money = .zero,
    /// What moved since the last balance.
    moved: Money = .zero,
    /// The line before, when it has no day: the first line of a cell of two.
    above: ?pdf.Line = null,

    pub const read = btgs.read;
    pub const closeDay = btgs.closeDay;
};
