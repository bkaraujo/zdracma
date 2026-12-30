//! The objects of the connection: the ids this side created and what each one is. Id 1 is the display; the server
//! tells (`wl_display.delete_id`) when it no longer knows an id, and only then is it forgotten here. Objects the server
//! makes (`wl_data_offer`) have ids of its own, from `protocol.server_ids` up, and are forgotten when destroyed.
const std = @import("std");
const Allocator = std.mem.Allocator;

const protocol = @import("infrastructure/ui/platform/linux/protocol.zig");

/// `last` is the last id this side gave: ids only go up, and none is given again.
pub const Objects = struct {
    gpa: Allocator,
    last: u32 = 1,
    map: std.AutoHashMapUnmanaged(u32, protocol.Interface) = .empty,

    pub fn init(gpa: Allocator) Allocator.Error!Objects {
        var self: Objects = .{ .gpa = gpa };
        errdefer self.deinit();
        try self.map.put(gpa, 1, .display);
        return self;
    }

    pub fn deinit(self: *Objects) void {
        self.map.deinit(self.gpa);
    }

    /// A new id, for `interface`.
    pub fn create(self: *Objects, interface: protocol.Interface) Allocator.Error!u32 {
        try self.map.put(self.gpa, self.last + 1, interface);
        self.last += 1;
        return self.last;
    }

    /// An id the server made, for `interface`.
    pub fn adopt(self: *Objects, id: u32, interface: protocol.Interface) Allocator.Error!void {
        try self.map.put(self.gpa, id, interface);
    }

    pub fn get(self: *const Objects, id: u32) ?protocol.Interface {
        return self.map.get(id);
    }

    pub fn remove(self: *Objects, id: u32) void {
        _ = self.map.remove(id);
    }
};
