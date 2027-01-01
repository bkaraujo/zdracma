//! The types of `screens/form/project_view`. The functions are in the other files of the directory; a type names the
//! ones that are its methods.
const records = @import("application/records.zig");
const project_view = @import("infrastructure/ui/screens/form/project_view/project_view.zig");
const lists = @import("infrastructure/ui/widgets.zig").list;

/// What was pressed on the project.
pub const Pressed = union(enum) { none, archive, reopen, edit, add, item: records.Item };

/// How far the two tables of the project, its groups and its items, are scrolled.
pub const View = struct {
    groups: lists.Scroll = .{},
    items: lists.Scroll = .{},

    pub const build = project_view.build;
};
