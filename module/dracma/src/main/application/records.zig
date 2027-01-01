//! What the ledger has on record, as the screens show it: `RecordsUseCase`, Plano de contas and Projetos.
//!
//! The public API of `records` in the application: the files of `application/records/` are private, and the build
//! refuses them to the rest of the code (`layer`).
const projects = @import("application/records/projects.zig");
pub const ProjectsUseCase = projects.ProjectsUseCase;
const use_case = @import("application/records/use_case.zig");
pub const ArchivedProject = use_case.ArchivedProject;
pub const Chart = use_case.Chart;
pub const Item = use_case.Item;
pub const Project = use_case.Project;
pub const ProjectCard = use_case.ProjectCard;
pub const ProjectGroup = use_case.ProjectGroup;
pub const Projects = use_case.Projects;
pub const RecordsUseCase = use_case.RecordsUseCase;
pub const Row = use_case.Row;
pub const Side = use_case.Side;
pub const Spend = use_case.Spend;
pub const chartPart = use_case.chartPart;
pub const projectsPart = use_case.projectsPart;
