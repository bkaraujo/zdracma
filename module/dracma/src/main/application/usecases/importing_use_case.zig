//! The prefixes of Importação as the screens list them: the rules of the ledger, each with what it gives to the lines whose
//! name starts with it and how many it was applied to. Saving and deleting one is up to `ChangeUseCase`. The results
//! live in `scratch` and borrow from the ledger: valid until it changes.
const std = @import("std");
const Allocator = std.mem.Allocator;

const texts = @import("commons/text.zig");
const Ledger = @import("domain/ledger/ledger.zig").Ledger;
const Id = @import("domain/shared/id.zig").Id;

/// What the list reads of the ledger: its accounts and its rules.
pub const part: @import("application/ports/shared_ledger.zig").Part = .{ .rules = true };

/// A prefix; what it does not fill is null, but the name of the category, blank without one.
pub const Prefix = struct {
    id: Id,
    prefix: []const u8,
    description: ?[]const u8,
    category: ?Id,
    /// "Despesas › Mercado": the category under its groups.
    category_name: []const u8,
    note: ?[]const u8,
    uses: u32,
};

/// Reads `ledger` and changes nothing.
pub const ImportingUseCase = struct {
    ledger: *const Ledger,

    /// The prefixes in alphabetical order; those with the search in one of their texts.
    pub fn prefixes(self: ImportingUseCase, scratch: Allocator, search: []const u8) Allocator.Error![]const Prefix {
        const entries = @import("application/usecases/entries_use_case.zig");
        const names: entries.EntriesUseCase = .{ .ledger = self.ledger };
        const wanted = try texts.normalize(scratch, search);
        var found: std.ArrayList(Prefix) = .empty;
        for (try self.ledger.rules.list(scratch)) |rule| {
            const one: Prefix = .{
                .id = rule.id,
                .prefix = rule.prefix,
                .description = rule.description,
                .category = rule.category,
                .category_name = if (rule.category) |id| try names.path(scratch, id) else "",
                .note = rule.note,
                .uses = rule.uses,
            };
            if (try has(scratch, one, wanted)) try found.append(scratch, one);
        }
        return found.items;
    }
};

/// Whether a text of the prefix has `wanted`, already normalized.
fn has(scratch: Allocator, one: Prefix, wanted: []const u8) Allocator.Error!bool {
    for ([_][]const u8{ one.prefix, one.description orelse "", one.category_name, one.note orelse "" }) |text| {
        if (std.mem.find(u8, try texts.normalize(scratch, text), wanted) != null) return true;
    }
    return false;
}
