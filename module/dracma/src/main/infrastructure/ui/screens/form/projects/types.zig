//! The types of `screens/form/projects`. The functions are in the other files of the directory; a type names the ones
//! that are its methods.
const records = @import("application/records.zig");
const stores = @import("domain/ledger.zig").projects;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const contexts = @import("infrastructure/ui/screens/context.zig");
const archives = @import("infrastructure/ui/screens/dialog/project_archive.zig");
const forms = @import("infrastructure/ui/screens/dialog/project_form.zig");
const views = @import("infrastructure/ui/screens/form/project_view.zig");
const projects_of = @import("infrastructure/ui/screens/form/projects/projects.zig");
const reported = @import("infrastructure/ui/screens/form/reported.zig");
const editors = @import("infrastructure/ui/widgets.zig").editor;

/// A group of the side and its open projects.
pub const Folder = struct { group: stores.Group, inside: []const records.ProjectCard };

/// A project of the main list and whether it is the one chosen.
pub const Listed = struct { project: records.ProjectCard, on: bool };

/// The state of the screen: the project chosen, what is open at the side, the dialogs and the two reports.
pub const Projects = struct {
    chosen: ?Id = null,
    /// The group shown open: only one at a time.
    opened: ?Id = null,
    /// The archived projects are listed.
    shelf: bool = false,
    archive: archives.Archive = .{},
    said: contexts.Note = .{},
    view: views.View = .{},
    project: forms.ProjectForm,
    group: forms.GroupForm,
    item: forms.ItemForm,
    /// The search of the side: the projects whose name has it.
    filter: editors.Editor,
    /// The groups and projects of the side.
    list: reported.Reported,
    /// The project chosen.
    one: reported.Reported,

    /// What stands beside the list: the project chosen, that its report is on its way, or that none is chosen.
    pub const Detail = union(enum) { none, waiting: reported.Found, project: *const records.Project };

    pub const init = projects_of.init;
    pub const deinit = projects_of.deinit;
    pub const build = projects_of.build;
    pub const overlays = projects_of.overlays;
    pub const archived = projects_of.archived;
};
