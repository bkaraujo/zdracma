//! What the screens open show of the ledger, shared by the two connections of the client mode: the reports note here what
//! they ask for (`remote_report_facade.zig`), a change names it to the server (`remote_ledger_store.zig`), which answers
//! it worked out again with the change in it, and the reports take that instead of asking. Each answer is taken once, and
//! only by a report already on the screen: a screen opened again always asks the server.
const std = @import("std");
const Allocator = std.mem.Allocator;

const reports = @import("application/usecases/screen_reports_use_case.zig");
const Id = @import("domain/shared.zig").id.Id;
const View = @import("infrastructure/http/wire/view_wire.zig").View;

/// Which report: each has one slot.
const Tag = std.meta.Tag(reports.Report);

/// The most the field takes, far under what the server takes of a head: what does not fit is asked for after.
pub const field_max = 4096;

/// What is on the screen, of one ledger at a time. Owns the paths and the bodies of its slots.
pub const ScreenViews = struct {
    gpa: Allocator,
    /// Held while the slots are read or written: the two connections are on different threads.
    guard: std.atomic.Mutex = .unlocked,
    /// The ledger the slots are of.
    ledger: Id = @splat(0),
    slots: std.EnumArray(Tag, ?Slot) = .initFill(null),

    /// The path last asked for, under the ledger, and what the last change says it shows.
    const Slot = struct { path: []const u8, body: ?[]const u8 = null };

    /// A report wanted, by its path under the ledger; `again` when it is already on the screen.
    pub const Asked = struct { ledger: Id, path: []const u8, again: bool };

    pub fn deinit(self: *ScreenViews) void {
        self.clear();
    }

    /// Notes that `tag` shows `asked`; what the last change says it shows, in `arena`, when it is there `again`.
    pub fn take(self: *ScreenViews, arena: Allocator, tag: Tag, asked: Asked) Allocator.Error!?[]const u8 {
        self.hold();
        defer self.guard.unlock();
        if (!std.mem.eql(u8, &self.ledger, &asked.ledger) or (!asked.again and whole(tag))) self.clear();
        self.ledger = asked.ledger;
        const slot = self.slots.getPtr(tag);
        if (slot.*) |*held| {
            if (std.mem.eql(u8, held.path, asked.path)) {
                const body = held.body orelse return null;
                defer self.drop(held);
                return if (asked.again) try arena.dupe(u8, body) else null;
            }
        }
        const path = try self.gpa.dupe(u8, asked.path);
        self.empty(slot);
        slot.* = .{ .path = path };
        return null;
    }

    /// What `ledger` has on the screen, as the field names it; what was not taken of the change before is dropped.
    pub fn names(self: *ScreenViews, arena: Allocator, ledger: Id) Allocator.Error![]const u8 {
        self.hold();
        defer self.guard.unlock();
        if (!std.mem.eql(u8, &self.ledger, &ledger)) return "";
        var out: std.ArrayList(u8) = .empty;
        for (&self.slots.values) |*slot| {
            const held = if (slot.*) |*found| found else continue;
            self.drop(held);
            if (out.items.len + held.path.len + 1 > field_max) continue;
            if (out.items.len > 0) try out.append(arena, ' ');
            try out.appendSlice(arena, held.path);
        }
        return out.items;
    }

    /// Keeps what the server answered with a change of `ledger`, for what is still on the screen.
    pub fn give(self: *ScreenViews, ledger: Id, views: []const View) Allocator.Error!void {
        self.hold();
        defer self.guard.unlock();
        if (!std.mem.eql(u8, &self.ledger, &ledger)) return;
        for (views) |view| {
            for (&self.slots.values) |*slot| {
                const held = if (slot.*) |*found| found else continue;
                if (!std.mem.eql(u8, held.path, view.path)) continue;
                const body = try self.gpa.dupe(u8, view.body);
                self.drop(held);
                held.body = body;
            }
        }
    }

    fn hold(self: *ScreenViews) void {
        // Held only for a few copies.
        while (!self.guard.tryLock()) std.atomic.spinLoopHint();
    }

    fn drop(self: *ScreenViews, slot: *Slot) void {
        if (slot.body) |body| self.gpa.free(body);
        slot.body = null;
    }

    fn empty(self: *ScreenViews, slot: *?Slot) void {
        if (slot.*) |*held| {
            self.drop(held);
            self.gpa.free(held.path);
        }
        slot.* = null;
    }

    fn clear(self: *ScreenViews) void {
        for (&self.slots.values) |*slot| self.empty(slot);
    }
};

/// Whether `tag` is a screen, whose opening leaves the one before, and not a panel or a drawer over one.
fn whole(tag: Tag) bool {
    return switch (tag) {
        .value, .memory, .project, .entry => false,
        else => true,
    };
}
