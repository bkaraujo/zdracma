//! The types of `importing/confirm/pending`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const changes = @import("domain/importing/confirm/changes.zig");
const new_line = @import("domain/importing/confirm/new_line.zig");
const lines_of = @import("domain/importing/confirm/pending/lines.zig");
const targets = @import("domain/importing/review/targets.zig");
const ledgers = @import("domain/ledger.zig");
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;

/// A line to write: into a category, or giving back a target.
pub const Entry = struct {
    index: i64,
    category: ?Id = null,
    /// Blank repeats the name of the bank.
    description: []const u8 = "",
    target: ?targets.Target = null,
    /// The item of a project of the leg of the category.
    link: ?new_line.Link = null,
};

/// The confirmation of one document: what each line adds goes to `changes`, and the ledger is only read.
pub const Pending = struct {
    ledger: *const ledgers.Ledger,
    a: Allocator,
    account: Id,
    source: ids.Source,
    changes: changes.Changes = .{},

    pub const write = lines_of.write;
    pub const givenBack = lines_of.givenBack;
};
