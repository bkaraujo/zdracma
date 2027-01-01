//! The dialogs of the projects screen: a project (name and group), a group (name) and an item (description,
//! category of expense and the value expected).
//!
//! The interface of `screens/dialog/project_form/`, for the rest of `screens/`.
const project_form = @import("infrastructure/ui/screens/dialog/project_form/project_form.zig");
pub const same = project_form.same;
const types = @import("infrastructure/ui/screens/dialog/project_form/types.zig");
pub const GroupForm = types.GroupForm;
pub const ItemForm = types.ItemForm;
pub const ProjectForm = types.ProjectForm;
