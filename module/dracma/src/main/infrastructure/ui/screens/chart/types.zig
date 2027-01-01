//! The types of `screens/chart`. The functions are in `chart.zig`; a type names the ones that are its methods.
const std = @import("std");

const records = @import("application/records.zig");
const Row = records.Row;
const charts = @import("infrastructure/ui/screens/chart/chart.zig");
const contexts = @import("infrastructure/ui/screens/context.zig");
const removals = @import("infrastructure/ui/screens/dialog/account_removal.zig");
const forms = @import("infrastructure/ui/screens/form/account_form.zig");
const reported = @import("infrastructure/ui/screens/form/reported.zig");
const trees = @import("infrastructure/ui/widgets.zig").tree;

pub const Id = @FieldType(Row, "id");

/// The screen: its dialogs, the groups closed and the report its rows come from.
pub const Chart = struct {
    /// The groups closed; the others show their accounts. The groups of the second level start closed.
    tree: trees.Tree(Id),
    gpa: std.mem.Allocator,
    form: forms.Form,
    removal: removals.Removal,
    said: contexts.Note = .{},
    report: reported.Reported,

    pub const init = charts.init;
    pub const deinit = charts.deinit;
    pub const reset = charts.reset;
    pub const build = charts.build;
    pub const overlays = charts.overlays;
    pub const seed = charts.seed;
    pub const row = charts.row;
    pub const freeze = charts.freeze;
};
