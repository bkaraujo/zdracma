//! Rules of category: a name that starts with the prefix goes to the category.
const std = @import("std");
const Allocator = std.mem.Allocator;

const texts = @import("commons/text.zig");
const charts = @import("domain/ledger/chart.zig");
const Chart = charts.Chart;
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const Limit = @import("domain/shared/limit.zig").Limit;
const refusals = @import("domain/shared/refusal.zig");
const Outcome = refusals.Outcome;
const Refusal = refusals.Refusal;

/// The length of a prefix, in characters.
pub const rule_prefix = Limit.of(.{ .id = "rule.prefix", .min = 3, .max = 80 });
pub const prefix_min = rule_prefix.min;
pub const prefix_max = rule_prefix.max;

/// `uses` counts the lines imported to the category of the rule.
pub const Rule = struct { id: Id, prefix: []const u8, category: Id, uses: u32 = 0 };

/// The rules of a ledger, by id.
pub const Rules = struct {
    /// Owns the prefixes; what is replaced lives until `deinit`.
    arena: std.heap.ArenaAllocator,
    map: std.array_hash_map.Auto(Id, Rule) = .empty,

    pub fn init(gpa: Allocator) Rules {
        return .{ .arena = .init(gpa) };
    }

    pub fn deinit(self: *Rules) void {
        self.arena.deinit();
    }

    pub fn put(self: *Rules, rule: Rule) Allocator.Error!void {
        const arena = self.arena.allocator();
        var copy = rule;
        copy.prefix = try arena.dupe(u8, rule.prefix);
        try self.map.put(arena, copy.id, copy);
    }

    pub fn remove(self: *Rules, id: Id) void {
        _ = self.map.orderedRemove(id);
    }

    /// The rules of accounts that go.
    pub fn removeCategories(self: *Rules, accounts: []const Id) void {
        for (accounts) |account| {
            var left = self.map.count();
            while (left > 0) {
                left -= 1;
                const rule = self.map.values()[left];
                if (ids.eql(rule.category, account)) self.remove(rule.id);
            }
        }
    }

    /// The rule that serves the name: that of the longest prefix.
    pub fn of(self: *const Rules, a: Allocator, name: []const u8) Allocator.Error!?Rule {
        const capitals = try texts.upper(a, try texts.compose(a, texts.strip(name)));
        var result: ?Rule = null;
        for (self.map.values()) |rule| {
            if (!std.mem.startsWith(u8, capitals, rule.prefix)) continue;
            const longest = if (result) |found| found.prefix.len else 0;
            if (rule.prefix.len > longest) result = rule;
        }
        return result;
    }

    /// By prefix.
    pub fn list(self: *const Rules, a: Allocator) Allocator.Error![]const Rule {
        const result = try a.dupe(Rule, self.map.values());
        std.mem.sort(Rule, result, {}, before);
        return result;
    }
};

fn before(_: void, a: Rule, b: Rule) bool {
    return std.mem.lessThan(u8, a.prefix, b.prefix);
}

/// Whether lines may be put in the account: below a root and not frozen.
pub fn isCategory(chart: *const Chart, account: Id) bool {
    const found = chart.find(account) orelse return false;
    return found.parent != null and !chart.frozen(account);
}

/// A rule as it is asked for, its prefix as typed: `save` cleans and checks it.
pub const Spec = struct { id: Id, prefix: []const u8, category: Id };

/// A new rule, or the new prefix and category of the one of `id`, which keeps its uses.
pub fn save(rules: *const Rules, chart: *const Chart, a: Allocator, spec: Spec) Allocator.Error!Outcome(Rule) {
    const prefix = try texts.upper(a, try texts.compose(a, texts.strip(spec.prefix)));
    if (prefixRefusal(prefix)) |refused| return .{ .refused = refused };
    for (rules.map.values()) |other| {
        if (ids.eql(other.id, spec.id) or !std.mem.eql(u8, other.prefix, prefix)) continue;
        return .{ .refused = Refusal.rule("rule.prefix.repeated").with("prefix", .{ .text = prefix }) };
    }
    if (!isCategory(chart, spec.category)) return .{ .refused = .validation("rule.category.invalid") };
    const uses = if (rules.map.get(spec.id)) |stored| stored.uses else 0;
    return .{ .done = .{ .id = spec.id, .prefix = prefix, .category = spec.category, .uses = uses } };
}

/// The new prefix and category of a rule that exists.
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
