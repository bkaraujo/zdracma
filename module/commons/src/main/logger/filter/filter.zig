//! The functions of `LogFilter`: the log level per scope, with hierarchical inheritance and a cache of the answers.
//!
//! A scope is a dotted name (`commons.uuid`): it inherits the level of the closest configured prefix
//! (`commons.uuid`, then `commons`) and falls back to the global level.
const std = @import("std");

const types = @import("logger/filter/types.zig");
const LogLevel = @import("logger/level/types.zig").LogLevel;

pub fn init(gpa: std.mem.Allocator, global: LogLevel) types.LogFilter {
    return .{ .gpa = gpa, .global = global };
}

pub fn deinit(self: *types.LogFilter) void {
    release(self.gpa, &self.scopes);
    self.scopes.deinit(self.gpa);
    release(self.gpa, &self.cache);
    self.cache.deinit(self.gpa);
}

/// Sets the global level; the answers already cached are dropped.
pub fn setGlobal(self: *types.LogFilter, level: LogLevel) void {
    self.global = level;
    release(self.gpa, &self.cache);
}

/// Sets the level of a scope (and of everything under it).
pub fn setScope(self: *types.LogFilter, scope: []const u8, level: LogLevel) !void {
    if (self.scopes.getPtr(scope)) |known| {
        known.* = level;
    } else {
        const owned = try self.gpa.dupe(u8, scope);
        errdefer self.gpa.free(owned);
        try self.scopes.put(self.gpa, owned, level);
    }
    release(self.gpa, &self.cache);
}

pub fn removeScope(self: *types.LogFilter, scope: []const u8) void {
    if (self.scopes.fetchRemove(scope)) |removed| self.gpa.free(removed.key);
    release(self.gpa, &self.cache);
}

pub fn clearScopes(self: *types.LogFilter) void {
    release(self.gpa, &self.scopes);
    release(self.gpa, &self.cache);
}

pub fn hasScopes(self: *const types.LogFilter) bool {
    return self.scopes.count() != 0;
}

/// The level in force for `scope`: its own, the closest prefix's, or the global one.
pub fn effective(self: *types.LogFilter, scope: []const u8) LogLevel {
    if (!self.hasScopes()) return self.global;
    if (self.cache.get(scope)) |cached| return cached;
    const level = resolve(self, scope);
    remember(self, scope, level);
    return level;
}

fn resolve(self: *const types.LogFilter, scope: []const u8) LogLevel {
    var current = scope;
    while (true) {
        if (self.scopes.get(current)) |level| return level;
        const dot = std.mem.lastIndexOfScalar(u8, current, '.') orelse return self.global;
        current = current[0..dot];
    }
}

/// The cache is an optimization: when memory is short the answer is simply not kept.
fn remember(self: *types.LogFilter, scope: []const u8, level: LogLevel) void {
    const owned = self.gpa.dupe(u8, scope) catch return;
    self.cache.put(self.gpa, owned, level) catch self.gpa.free(owned);
}

fn release(gpa: std.mem.Allocator, levels: *types.Levels) void {
    var keys = levels.keyIterator();
    while (keys.next()) |key| gpa.free(key.*);
    levels.clearRetainingCapacity();
}
