//! The functions of `wire/import_wire`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const reviews = @import("application/importing.zig").review;
const date = @import("commons/time.zig").date;
const types = @import("infrastructure/http/wire/import_wire/types.zig");
const Conflicts = types.Conflicts;
const Held = types.Held;
const Id = types.Id;
const ImportAccount = types.ImportAccount;
const ImportFile = types.ImportFile;
const ImportLine = types.ImportLine;
const ImportPrefix = types.ImportPrefix;
const ImportPrefixSpec = types.ImportPrefixSpec;
const ImportPrefixes = types.ImportPrefixes;
const ImportReview = types.ImportReview;

// To the wire.

pub fn reviewOf(scratch: Allocator, found: reviews.Review) Allocator.Error!ImportReview {
    const accounts = try scratch.alloc(ImportAccount, found.accounts.len);
    for (accounts, found.accounts) |*slot, account| slot.* = .{ .id = account.id, .name = account.name };
    const lines = try scratch.alloc(ImportLine, found.lines.len);
    for (lines, found.lines) |*slot, line| slot.* = .{
        .index = line.index,
        .day = date.serial(line.day),
        .name = line.name,
        .amount = line.amount.cents,
        .status = @enumFromInt(@intFromEnum(line.status)),
        .include = line.include,
        .category = line.category,
        .category_name = line.category_name,
        .color = line.color,
        .source = @enumFromInt(@intFromEnum(line.source)),
        .description = line.description,
        .note = line.note,
        .prefix = line.prefix,
    };
    const document = found.document;
    return .{
        .issuer = @enumFromInt(@intFromEnum(document.issuer)),
        .kind = @enumFromInt(@intFromEnum(document.kind)),
        .digits = if (document.account) |digits| try scratch.dupe(u8, &digits) else "",
        .from = date.serial(document.from),
        .to = date.serial(document.to),
        .declared = document.declared.cents,
        .total = found.total.cents,
        .matches = found.matches,
        .accounts = accounts,
        .account = found.account,
        .lines = lines,
        .count = found.count,
        .chosen_total = found.chosen_total.cents,
        .missing = found.missing,
        .duplicates = found.duplicates,
        .warning = found.warning,
    };
}

pub fn prefixesOf(scratch: Allocator, found: []const @import("application/importing.zig").Prefix) Allocator.Error!ImportPrefixes {
    const prefixes = try scratch.alloc(ImportPrefix, found.len);
    for (prefixes, found) |*slot, each| slot.* = .{
        .id = each.id,
        .prefix = each.prefix,
        .description = each.description orelse "",
        .category = each.category,
        .category_name = each.category_name,
        .note = each.note orelse "",
        .uses = each.uses,
    };
    return .{ .prefixes = prefixes };
}

pub fn conflictsOf(scratch: Allocator, found: []const reviews.Held) Allocator.Error!Conflicts {
    const held = try scratch.alloc(Held, found.len);
    for (held, found) |*slot, each| slot.* = .{
        .id = each.id,
        .day = date.serial(each.day),
        .description = each.description,
        .reason = if (each.account_deleted) .account_deleted else .month_closed,
        .amount = each.amount.cents,
    };
    return .{ .held = held };
}

// From the wire.

pub fn prefixFrom(id: Id, sent: ImportPrefixSpec) @import("domain/importing.zig").rule.Spec {
    return .{ .id = id, .prefix = sent.prefix, .category = sent.category, .description = sent.description, .note = sent.note };
}

pub fn choicesFrom(scratch: Allocator, file: ImportFile) Allocator.Error![]const reviews.Choice {
    const result = try scratch.alloc(reviews.Choice, file.choices.len);
    for (result, file.choices) |*slot, choice| {
        slot.* = .{ .index = choice.index, .include = choice.include, .category = choice.category, .description = choice.description };
    }
    return result;
}
