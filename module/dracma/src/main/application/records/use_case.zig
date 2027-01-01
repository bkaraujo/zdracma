//! Use cases of the screens of the records (Plano de contas, and next Projetos and Orçamento) as the server computes
//! them: what each screen shows of the ledger comes ready, so that a client only draws it. The results live in
//! `scratch` and borrow from the ledger: valid until it changes.
//!
//! The interface of `records/use_case/`, for the rest of `records` and for `records.zig`, which gives it out.
const figures = @import("application/records/use_case/figures.zig");
pub const chartPart = figures.chartPart;
pub const projectsPart = figures.projectsPart;
const types = @import("application/records/use_case/types.zig");
pub const ArchivedProject = types.ArchivedProject;
pub const Chart = types.Chart;
pub const Item = types.Item;
pub const Project = types.Project;
pub const ProjectCard = types.ProjectCard;
pub const ProjectGroup = types.ProjectGroup;
pub const Projects = types.Projects;
pub const RecordsUseCase = types.RecordsUseCase;
pub const Row = types.Row;
pub const Side = types.Side;
pub const Spend = types.Spend;
