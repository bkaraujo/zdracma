//! Projetos: at the side, the groups of projects, one open at a time, each project with how far it went; the projects
//! without a group; and the archived ones, out of the main list, behind their own toggle. At the right, the project
//! chosen. The search of the projects is at the side, over the list. "Novo projeto" in the screen's tools, "Novo
//! grupo" at the side; arquivar asks first, and an archived project is
//! read only until reopened. The list and the project come from their reports (`reported.zig`): in the client mode
//! the server computes them.
//!
//! The interface of `screens/form/projects/`, for the rest of `screens/`.
const types = @import("infrastructure/ui/screens/form/projects/types.zig");
pub const Projects = types.Projects;
