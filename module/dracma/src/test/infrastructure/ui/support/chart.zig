//! What the tests of the chart of accounts share: the ids of its screen and dialogs and the accounts by row or name.
const std = @import("std");

const desks = @import("desk.zig");
const Desk = desks.Desk;
const ids = @import("domain/shared.zig").id;
const uis = @import("infrastructure/ui/toolkit.zig").ui;

pub const screen = desks.content.child("screen");
pub const rows = screen.child("tree").child("accounts").child("rows").child("rows");
pub const dialog = uis.Id.root.child("account");
pub const form = dialog.child("card");
pub const type_field = form.child("choices").child("type").child("field");
pub const parent_field = form.child("choices").child("parent").child("field");
pub const type_rows = dialog.child("type_list").child("box").child("options");
pub const parent_rows = dialog.child("parent_list").child("box").child("options");
/// The same, while there are more than fit: beside the scroll bar.
pub const long_type_rows = type_rows.child("rows");
pub const long_parent_rows = parent_rows.child("rows");
pub const removal = uis.Id.root.child("removal").child("card");

pub fn chart(desk: *Desk) *@import("infrastructure/ui/screens/chart.zig").Chart {
    return &desk.application.screens.chart;
}

/// The row of the account named `name`, by its text.
pub fn rowOf(desk: *Desk, name: []const u8) !uis.Id {
    var index: usize = 0;
    while (index < 60) : (index += 1) {
        const row = rows.at(index);
        if (desk.rect(row).w == 0) continue;
        const id = rowAccount(desk, index) orelse continue;
        if (std.mem.eql(u8, desk.application.book.?.ledger().chart.get(id).name, name)) return row;
    }
    return error.NotFound;
}

pub fn rowAccount(desk: *Desk, index: usize) ?ids.Id {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const chart_ = &desk.application.book.?.ledger().chart;
    const all = chart_.ordered(arena.allocator(), chart_.rootIds(arena.allocator()) catch return null) catch return null;
    if (index >= all.len) return null;
    return all[index];
}

pub fn accountNamed(chart_: anytype, name: []const u8) ids.Id {
    for (chart_.accounts.values()) |account| {
        if (std.mem.eql(u8, account.name, name)) return account.id;
    }
    return @splat(0);
}
