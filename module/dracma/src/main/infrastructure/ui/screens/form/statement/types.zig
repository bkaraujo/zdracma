//! The types of `screens/form/statement`. The functions are in the other files of the directory; a type names the ones
//! that are its methods.
const std = @import("std");

const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const entries = @import("infrastructure/ui/screens/dialog/entry_form.zig");
const removals = @import("infrastructure/ui/screens/dialog/entry_removal.zig");
const drawers = @import("infrastructure/ui/screens/dialog/statement_drawer.zig");
const reported = @import("infrastructure/ui/screens/form/reported.zig");
const statement_of = @import("infrastructure/ui/screens/form/statement/statement.zig");
const lists = @import("infrastructure/ui/widgets.zig").list;

/// The state of the screen: the accounts checked, what is counted, the report, and the drawer and the dialogs.
pub const Statement = struct {
    gpa: std.mem.Allocator,
    /// The accounts counted, once one was checked or unchecked by hand; none while they are those of their type (the
    /// banks).
    chosen: ?[]const Id = null,
    /// Goes up with every box checked or unchecked.
    picks: u32 = 0,
    /// What is counted and shown: 0 realized, 1 both, 2 planned.
    show: usize = 1,
    scroll: lists.Scroll = .{},
    /// Of the list of the accounts at the left, which has a bar when they do not all fit.
    accounts_scroll: lists.Scroll = .{},
    drawer: drawers.Drawer,
    removal: removals.Removal = .{},
    entry: entries.Entry,
    report: reported.Reported,

    /// A row of the list of the accounts: the title of a group, or an account (its place in `accounts`).
    pub const Place = union(enum) { title: []const u8, account: usize };

    /// An account with a statement (its place in the report), and its place in the list (its key).
    pub const Member = struct { at: usize, index: usize };

    pub const init = statement_of.init;
    pub const deinit = statement_of.deinit;
    pub const wake = statement_of.wake;
    pub const build = statement_of.build;
    pub const overlays = statement_of.overlays;
};
