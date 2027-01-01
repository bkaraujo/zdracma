//! The methods of `Rule` and `Rules`: keeping the rules and finding the one that serves a name.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("domain/ledger/rules/types.zig");
const Rule = types.Rule;
const Rules = types.Rules;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;

/// Whether it gives nothing to a line.
pub fn empty(self: Rule) bool {
    return self.category == null and self.description == null and self.note == null;
}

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
    if (rule.description) |text| copy.description = try arena.dupe(u8, text);
    if (rule.note) |text| copy.note = try arena.dupe(u8, text);
    try self.map.put(arena, copy.id, copy);
}

pub fn remove(self: *Rules, id: Id) void {
    _ = self.map.orderedRemove(id);
}

/// The rules lose the accounts that go; one left with nothing to give goes too.
pub fn removeCategories(self: *Rules, accounts: []const Id) void {
    for (accounts) |account| {
        var left = self.map.count();
        while (left > 0) {
            left -= 1;
            const rule = &self.map.values()[left];
            const category = rule.category orelse continue;
            if (!ids.eql(category, account)) continue;
            rule.category = null;
            if (rule.empty()) self.remove(rule.id);
        }
    }
}

/// The rule that serves the name: that of the longest prefix.
pub fn of(self: *const Rules, a: Allocator, name: []const u8) Allocator.Error!?Rule {
    const texts = @import("commons/text.zig");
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

fn before(_: void, a: Rule, b: Rule) bool {
    return std.mem.lessThan(u8, a.prefix, b.prefix);
}
