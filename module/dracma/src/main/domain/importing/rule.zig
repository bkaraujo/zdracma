//! What a rule of import may have. The rules of a ledger are `ledger.rules`.
//!
//! Read as `importing.rule`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const texts = @import("commons/text.zig");
const Rule = @import("domain/ledger.zig").rules.Rule;
const Rules = @import("domain/ledger.zig").rules.Rules;
const charts = @import("domain/ledger.zig").chart;
const Chart = charts.Chart;
const Limit = @import("domain/shared.zig").limit.Limit;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const refusals = @import("domain/shared.zig").refusal;
const Outcome = refusals.Outcome;
const Refusal = refusals.Refusal;

/// The length of a prefix, in characters.
pub const rule_prefix = Limit.of(.{ .id = "rule.prefix", .min = 3, .max = 80 });

pub const prefix_min = rule_prefix.min;

pub const prefix_max = rule_prefix.max;

/// A rule as it is asked for, its texts as typed: `save` cleans and checks it.
pub const Spec = struct { id: Id, prefix: []const u8, category: ?Id = null, description: ?[]const u8 = null, note: ?[]const u8 = null };

/// Whether lines may be put in the account: below a root and not frozen.
pub fn isCategory(chart: *const Chart, account: Id) bool {
    const found = chart.find(account) orelse return false;
    return found.parent != null and !chart.frozen(account);
}

/// A new rule, or what the one of `id` is now, which keeps its uses.
pub fn save(rules: *const Rules, chart: *const Chart, a: Allocator, spec: Spec) Allocator.Error!Outcome(Rule) {
    const prefix = try texts.upper(a, try texts.compose(a, texts.strip(spec.prefix)));
    if (prefixRefusal(prefix)) |refused| return .{ .refused = refused };
    for (rules.map.values()) |other| {
        if (ids.eql(other.id, spec.id) or !std.mem.eql(u8, other.prefix, prefix)) continue;
        return .{ .refused = Refusal.rule("rule.prefix.repeated").with("prefix", .{ .text = prefix }) };
    }
    if (spec.category) |category| {
        if (!isCategory(chart, category) and !keeps(rules, chart, spec.id, category)) return .{ .refused = .validation("rule.category.invalid") };
    }

    const check = @import("domain/ledger.zig").transaction.check;
    const result: Rule = .{
        .id = spec.id,
        .prefix = prefix,
        .category = spec.category,
        .description = try check.optional(a, spec.description),
        .note = try check.optional(a, spec.note),
        .uses = if (rules.map.get(spec.id)) |stored| stored.uses else 0,
    };
    if (check.lengths(result.description, null, result.note)) |refused| return .{ .refused = refused };
    return if (result.empty()) .{ .refused = .validation("rule.empty") } else .{ .done = result };
}

/// Whether the rule has the category already: one made inactive after it stays, though no other rule may take it.
fn keeps(rules: *const Rules, chart: *const Chart, id: Id, category: Id) bool {
    const stored = rules.map.get(id) orelse return false;
    return ids.eql(stored.category orelse return false, category) and chart.find(category) != null;
}

/// What a rule that exists is now.
pub fn update(rules: *const Rules, chart: *const Chart, a: Allocator, spec: Spec) Allocator.Error!Outcome(Rule) {
    if (!rules.map.contains(spec.id)) return .{ .refused = missing(spec.id) };
    return save(rules, chart, a, spec);
}

pub fn delete(rules: *const Rules, id: Id) Outcome(Id) {
    return if (rules.map.contains(id)) .{ .done = id } else .{ .refused = missing(id) };
}

fn missing(id: Id) Refusal {
    return Refusal.notFound("rule.not_found").with("id", .{ .id = id });
}

fn prefixRefusal(prefix: []const u8) ?Refusal {
    const length = texts.length(prefix);
    if (length == 0) return Refusal.validation("rule.prefix.required");
    if (rule_prefix.under(length)) return Refusal.validation("rule.prefix.too_short").with("min", .{ .plain = prefix_min });
    if (rule_prefix.over(length)) return Refusal.validation("rule.prefix.too_long").with("max", .{ .plain = prefix_max });
    return null;
}
