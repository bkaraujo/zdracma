//! The state of a table whose rows are a tree: which groups are closed, and what opens or closes one. Every tree table
//! behaves the same: a group opens or closes with the "+"/"−" button of its row or with a click anywhere on the row;
//! some groups start closed (`seed`); `reset` forgets what the user opened, for when the screen is left. The table
//! itself (header, scroll bar, rows in sight) is `table.zig`; what is a parent of what is the screen's.
const std = @import("std");

const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;

/// Side of the toggle button, logical pixels.
pub const toggle_side = 24;

/// The closed groups of a tree whose rows are known by `Key`.
pub fn Tree(comptime Key: type) type {
    const themes = @import("infrastructure/ui/toolkit/theme.zig");
    const lists = @import("infrastructure/ui/widgets/list.zig");
    return struct {
        const Self = @This();

        gpa: std.mem.Allocator,
        closed: std.AutoHashMapUnmanaged(Key, void) = .empty,
        /// Where the rows are scrolled to.
        scroll: lists.Scroll = .{},
        /// `seed` already ran since the last `reset`.
        seeded: bool = false,
        /// A search is on: every group shows open, whatever the user closed.
        searching: bool = false,

        pub fn init(gpa: std.mem.Allocator) Self {
            return .{ .gpa = gpa };
        }

        pub fn deinit(self: *Self) void {
            self.closed.deinit(self.gpa);
        }

        /// Everything open again, and `seed` may run again.
        pub fn reset(self: *Self) void {
            self.closed.clearRetainingCapacity();
            self.seeded = false;
            self.scroll = .{};
        }

        /// Closes `keys`, once until the next `reset` (the user may open them after).
        pub fn seed(self: *Self, keys: []const Key) !void {
            if (self.seeded) return;
            self.seeded = true;
            for (keys) |key| try self.closed.put(self.gpa, key, {});
        }

        pub fn isClosed(self: *const Self, key: Key) bool {
            return !self.searching and self.closed.contains(key);
        }

        /// Opens a closed group, closes an open one.
        pub fn flip(self: *Self, key: Key) !void {
            if (!self.closed.remove(key)) try self.closed.put(self.gpa, key, {});
        }

        /// The "+" or "−" button of a group's row; a click flips it.
        pub fn toggle(self: *Self, ui: *Ui, theme: *const themes.Theme, key: Key) !void {
            const shut = self.isClosed(key);
            const square: uis.Size = .{ .fixed = ui.px(toggle_side) };

            const buttons = @import("infrastructure/ui/widgets/button.zig");
            if (!try buttons.button(ui, theme, .{ .name = "toggle" }, if (shut) "+" else "−", .{ .kind = .quiet, .width = square })) return;
            try self.flip(key);
        }

        /// The room of the button in a row with no children, so the names line up.
        pub fn spacer(ui: *Ui) !void {
            _ = try ui.leaf(.{ .name = "toggle" }, .{ .width = .{ .fixed = ui.px(toggle_side) } });
        }

        /// A click anywhere on the row (`state` is `table.row`'s) flips its group, when it has rows under it. The
        /// buttons on the row take their own clicks, so this one is for the rest of it.
        pub fn rowClicked(self: *Self, state: uis.Interaction, key: Key, has_children: bool) !void {
            if (state.clicked and has_children and !self.searching) try self.flip(key);
        }
    };
}
