//! Log level per scope, with hierarchical inheritance and a cache of the answers.
//!
//! A scope is a dotted name (`commons.uuid`): it inherits the level of the closest configured prefix
//! (`commons.uuid`, then `commons`) and falls back to the global level. Not thread-safe: the owner locks.

const std = @import("std");
const types = @import("logger/types.zig");

const LogLevel = types.LogLevel;
const Levels = std.StringHashMapUnmanaged(LogLevel);

pub const LogFilter = struct {
    allocator: std.mem.Allocator,
    global: LogLevel,
    scopes: Levels = .empty,
    cache: Levels = .empty,

    pub fn init(allocator: std.mem.Allocator, global: LogLevel) LogFilter {
        return .{ .allocator = allocator, .global = global };
    }

    pub fn deinit(self: *LogFilter) void {
        release(self.allocator, &self.scopes);
        self.scopes.deinit(self.allocator);
        release(self.allocator, &self.cache);
        self.cache.deinit(self.allocator);
    }

    /// Sets the global level; the answers already cached are dropped.
    pub fn setGlobal(self: *LogFilter, level: LogLevel) void {
        self.global = level;
        release(self.allocator, &self.cache);
    }

    /// Sets the level of a scope (and of everything under it).
    pub fn setScope(self: *LogFilter, scope: []const u8, level: LogLevel) !void {
        if (self.scopes.getPtr(scope)) |known| {
            known.* = level;
        } else {
            const owned = try self.allocator.dupe(u8, scope);
            errdefer self.allocator.free(owned);
            try self.scopes.put(self.allocator, owned, level);
        }
        release(self.allocator, &self.cache);
    }

    pub fn removeScope(self: *LogFilter, scope: []const u8) void {
        if (self.scopes.fetchRemove(scope)) |removed| self.allocator.free(removed.key);
        release(self.allocator, &self.cache);
    }

    pub fn clearScopes(self: *LogFilter) void {
        release(self.allocator, &self.scopes);
        release(self.allocator, &self.cache);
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
        const owned = self.allocator.dupe(u8, scope) catch return;
        self.cache.put(self.allocator, owned, level) catch self.allocator.free(owned);
    }
};

fn release(allocator: std.mem.Allocator, levels: *Levels) void {
    var keys = levels.keyIterator();
    while (keys.next()) |key| allocator.free(key.*);
    levels.clearRetainingCapacity();
}
