//! The header fields of a message: names kept in lower case, in arrival order, validated against injection.

const std = @import("std");
const Allocator = std.mem.Allocator;

/// One header field. Inside `Headers` the name is in lower case and the arena owns both slices.
pub const Entry = struct { name: []const u8, value: []const u8 };

/// `InvalidHeader`: a name that is not a token, or a value with CR, LF or NUL.
pub const Error = error{InvalidHeader} || Allocator.Error;

/// The fields in arrival order, repetitions included. It has no `deinit`: the arena given to `add` and `set` owns it.
pub const Headers = struct {
    entries: std.ArrayList(Entry) = .empty,

    /// Adds a field after the existing ones; `arena` owns the copies.
    pub fn add(self: *Headers, arena: Allocator, name: []const u8, value: []const u8) Error!void {
        try self.entries.append(arena, try entry(arena, name, value));
    }

    /// Replaces the first field called `name` and drops its repetitions, or adds it.
    pub fn set(self: *Headers, arena: Allocator, name: []const u8, value: []const u8) Error!void {
        const fresh = try entry(arena, name, value);
        var kept: usize = 0;
        var replaced = false;
        for (self.entries.items) |existing| {
            if (!std.mem.eql(u8, existing.name, fresh.name)) {
                self.entries.items[kept] = existing;
                kept += 1;
            } else if (!replaced) {
                self.entries.items[kept] = fresh;
                kept += 1;
                replaced = true;
            }
        }
        self.entries.shrinkRetainingCapacity(kept);
        if (!replaced) try self.entries.append(arena, fresh);
    }

    /// The first value of `name`, case-insensitive.
    pub fn get(self: *const Headers, name: []const u8) ?[]const u8 {
        for (self.entries.items) |existing| {
            if (std.ascii.eqlIgnoreCase(existing.name, name)) return existing.value;
        }
        return null;
    }

    /// The value of `name`, null without it; an error when the field came more than once.
    pub fn only(self: *const Headers, name: []const u8) error{BadRequest}!?[]const u8 {
        var found: ?[]const u8 = null;
        for (self.entries.items) |existing| {
            if (!std.ascii.eqlIgnoreCase(existing.name, name)) continue;
            if (found != null) return error.BadRequest;
            found = existing.value;
        }
        return found;
    }

    pub fn count(self: *const Headers) usize {
        return self.entries.items.len;
    }
};

fn entry(arena: Allocator, name: []const u8, value: []const u8) Error!Entry {
    if (!validName(name) or !validValue(value)) return error.InvalidHeader;
    const lower = try std.ascii.allocLowerString(arena, name);
    return .{ .name = lower, .value = try arena.dupe(u8, value) };
}

/// Whether `name: value` can go on the wire as it is.
pub fn valid(name: []const u8, value: []const u8) bool {
    return validName(name) and validValue(value);
}

/// An RFC 9110 token: letters, digits and ``!#$%&'*+-.^_`|~``.
fn validName(name: []const u8) bool {
    if (name.len == 0) return false;
    for (name) |char| {
        if (!std.ascii.isAlphanumeric(char) and std.mem.findScalar(u8, "!#$%&'*+-.^_`|~", char) == null) return false;
    }
    return true;
}

/// No CR, LF or NUL: they would split the message.
fn validValue(value: []const u8) bool {
    return std.mem.findAny(u8, value, "\r\n\x00") == null;
}
