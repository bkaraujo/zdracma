//! The functions of `client/screen_views`; the types name the ones that are their methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const Id = @import("domain/shared.zig").id.Id;
const types = @import("infrastructure/http/client/screen_views/types.zig");
const ScreenViews = types.ScreenViews;
const Tag = types.Tag;
const View = @import("infrastructure/http/wire.zig").view.View;

/// The most the field takes, far under what the server takes of a head: what does not fit is asked for after.
pub const field_max = 4096;

pub fn deinit(self: *ScreenViews) void {
    clear(self);
}

/// Notes that `tag` shows `asked`; what the last change says it shows, in `arena`, when it is there `again`.
pub fn take(self: *ScreenViews, arena: Allocator, tag: Tag, asked: ScreenViews.Asked) Allocator.Error!?[]const u8 {
    hold(self);
    defer self.guard.unlock();
    if (!std.mem.eql(u8, &self.ledger, &asked.ledger) or (!asked.again and whole(tag))) clear(self);
    self.ledger = asked.ledger;
    const slot = self.slots.getPtr(tag);
    if (slot.*) |*held| {
        if (std.mem.eql(u8, held.path, asked.path)) {
            const body = held.body orelse return null;
            defer drop(self, held);
            return if (asked.again) try arena.dupe(u8, body) else null;
        }
    }
    const path = try self.gpa.dupe(u8, asked.path);
    empty(self, slot);
    slot.* = .{ .path = path };
    return null;
}

/// What `ledger` has on the screen, as the field names it; what was not taken of the change before is dropped.
pub fn names(self: *ScreenViews, arena: Allocator, ledger: Id) Allocator.Error![]const u8 {
    hold(self);
    defer self.guard.unlock();
    if (!std.mem.eql(u8, &self.ledger, &ledger)) return "";
    var out: std.ArrayList(u8) = .empty;
    for (&self.slots.values) |*slot| {
        const held = if (slot.*) |*found| found else continue;
        drop(self, held);
        if (out.items.len + held.path.len + 1 > field_max) continue;
        if (out.items.len > 0) try out.append(arena, ' ');
        try out.appendSlice(arena, held.path);
    }
    return out.items;
}

/// Keeps what the server answered with a change of `ledger`, for what is still on the screen.
pub fn give(self: *ScreenViews, ledger: Id, views: []const View) Allocator.Error!void {
    hold(self);
    defer self.guard.unlock();
    if (!std.mem.eql(u8, &self.ledger, &ledger)) return;
    for (views) |view| {
        for (&self.slots.values) |*slot| {
            const held = if (slot.*) |*found| found else continue;
            if (!std.mem.eql(u8, held.path, view.path)) continue;
            const body = try self.gpa.dupe(u8, view.body);
            drop(self, held);
            held.body = body;
        }
    }
}

fn hold(self: *ScreenViews) void {
    // Held only for a few copies.
    while (!self.guard.tryLock()) std.atomic.spinLoopHint();
}

fn drop(self: *ScreenViews, slot: *ScreenViews.Slot) void {
    if (slot.body) |body| self.gpa.free(body);
    slot.body = null;
}

fn empty(self: *ScreenViews, slot: *?ScreenViews.Slot) void {
    if (slot.*) |*held| {
        drop(self, held);
        self.gpa.free(held.path);
    }
    slot.* = null;
}

fn clear(self: *ScreenViews) void {
    for (&self.slots.values) |*slot| empty(self, slot);
}

/// Whether `tag` is a screen, whose opening leaves the one before, and not a panel or a drawer over one.
fn whole(tag: Tag) bool {
    return switch (tag) {
        .value, .memory, .project, .entry => false,
        else => true,
    };
}
