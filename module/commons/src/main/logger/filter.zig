//! Log level per scope, with hierarchical inheritance and a cache of the answers.
//!
//! A scope is a dotted name (`commons.uuid`): it inherits the level of the closest configured prefix
//! (`commons.uuid`, then `commons`) and falls back to the global level. Not thread-safe: the owner locks.

const std = @import("std");

const types = @import("logger/types.zig");
const LogLevel = types.LogLevel;

/// A level by scope; the filter owns the keys, which `release` frees.
const Levels = std.StringHashMapUnmanaged(LogLevel);

/// `scopes` are the levels set; `cache`, the answers already given, dropped whenever a level changes.
pub const LogFilter = struct {
    gpa: std.mem.Allocator,
    global: LogLevel,
    scopes: Levels = .empty,
    cache: Levels = .empty,

    pub fn init(gpa: std.mem.Allocator, global: LogLevel) LogFilter {
        return .{ .gpa = gpa, .global = global };
    }

    pub fn deinit(self: *LogFilter) void {
        release(self.gpa, &self.scopes);
        self.scopes.deinit(self.gpa);
        release(self.gpa, &self.cache);
        self.cache.deinit(self.gpa);
    }

    /// Sets the global level; the answers already cached are dropped.
    pub fn setGlobal(self: *LogFilter, level: LogLevel) void {
        self.global = level;
        release(self.gpa, &self.cache);
    }

    /// Sets the level of a scope (and of everything under it).
    pub fn setScope(self: *LogFilter, scope: []const u8, level: LogLevel) !void {
        if (self.scopes.getPtr(scope)) |known| {
            known.* = level;
        } else {
            const owned = try self.gpa.dupe(u8, scope);
            errdefer self.gpa.free(owned);
            try self.scopes.put(self.gpa, owned, level);
        }
        release(self.gpa, &self.cache);
    }

    pub fn removeScope(self: *LogFilter, scope: []const u8) void {
        if (self.scopes.fetchRemove(scope)) |removed| self.gpa.free(removed.key);
        release(self.gpa, &self.cache);
    }

    pub fn clearScopes(self: *LogFilter) void {
        release(self.gpa, &self.scopes);
        release(self.gpa, &self.cache);
    }

    pub fn hasScopes(self: *const LogFilter) bool {
        return self.scopes.count() != 0;
    }

    /// The level in force for `scope`: its own, the closest prefix's, or the global one.
    pub fn effective(self: *LogFilter, scope: []const u8) LogLevel {
        if (!self.hasScopes()) return self.global;
        if (self.cache.get(scope)) |cached| return cached;
        const level = self.resolve(scope);
        self.remember(scope, level);
        return level;
    }

    fn resolve(self: *const LogFilter, scope: []const u8) LogLevel {
        var current = scope;
        while (true) {
            if (self.scopes.get(current)) |level| return level;
            const dot = std.mem.lastIndexOfScalar(u8, current, '.') orelse return self.global;
            current = current[0..dot];
        }
    }

    /// The cache is an optimization: when memory is short the answer is simply not kept.
    fn remember(self: *LogFilter, scope: []const u8, level: LogLevel) void {
        const owned = self.gpa.dupe(u8, scope) catch return;
        self.cache.put(self.gpa, owned, level) catch self.gpa.free(owned);
    }
};

fn release(gpa: std.mem.Allocator, levels: *Levels) void {
    var keys = levels.keyIterator();
    while (keys.next()) |key| gpa.free(key.*);
    levels.clearRetainingCapacity();
}
