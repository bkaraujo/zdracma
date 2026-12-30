//! The types of `logger/filter`. The functions are in the other files of the directory; a type names the ones that are its
//! methods.
const std = @import("std");

const filters = @import("logger/filter/filter.zig");
const LogLevel = @import("logger/level/types.zig").LogLevel;

/// A level by scope; the filter owns the keys.
pub const Levels = std.StringHashMapUnmanaged(LogLevel);

/// The level of each scope. `scopes` are the levels set; `cache`, the answers already given, dropped whenever a level
/// changes. Not thread-safe: the owner locks.
pub const LogFilter = struct {
    gpa: std.mem.Allocator,
    global: LogLevel,
    scopes: Levels = .empty,
    cache: Levels = .empty,

    pub const init = filters.init;
    pub const deinit = filters.deinit;
    pub const setGlobal = filters.setGlobal;
    pub const setScope = filters.setScope;
    pub const removeScope = filters.removeScope;
    pub const clearScopes = filters.clearScopes;
    pub const hasScopes = filters.hasScopes;
    pub const effective = filters.effective;
};

/// What became of an environment variable. `ignored`: it is not of the logger; `invalid`: it is, but its level is
/// unknown or its scope can't be set.
pub const Outcome = enum { ignored, applied, invalid };
