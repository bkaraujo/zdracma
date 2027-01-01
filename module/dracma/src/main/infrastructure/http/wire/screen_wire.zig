//! The messages of the screens the server computes (Extrato, Parcelamentos, Lançar, Plano de contas, Projetos and
//! Orçamento), in Protocol Buffers
//! (`commons/protobuf.zig`): what a screen shows comes ready from the server, and the client only draws it. Ids travel as
//! their 16 bytes, money as cents, a day as days since 1970-01-01. Every default is the zero of its type, as the wire
//! leaves it out.
//!
//! The interface of `wire/screen_wire/`, read as `wire.screen`.
const screen_wire = @import("infrastructure/http/wire/screen_wire/screen_wire.zig");
pub const budgetFrom = screen_wire.budgetFrom;
pub const budgetOf = screen_wire.budgetOf;
pub const chartFrom = screen_wire.chartFrom;
pub const chartOf = screen_wire.chartOf;
pub const choicesOf = screen_wire.choicesOf;
pub const installmentsFrom = screen_wire.installmentsFrom;
pub const installmentsOf = screen_wire.installmentsOf;
pub const launchFrom = screen_wire.launchFrom;
pub const projectFrom = screen_wire.projectFrom;
pub const projectOf = screen_wire.projectOf;
pub const projectsFrom = screen_wire.projectsFrom;
pub const projectsOf = screen_wire.projectsOf;
pub const showOf = screen_wire.showOf;
pub const statementFrom = screen_wire.statementFrom;
pub const statementOf = screen_wire.statementOf;
const types = @import("infrastructure/http/wire/screen_wire/types.zig");
pub const AccountSpec = types.AccountSpec;
pub const AccountType = types.AccountType;
pub const Archive = types.Archive;
pub const ArchivedProject = types.ArchivedProject;
pub const Budget = types.Budget;
pub const BudgetCell = types.BudgetCell;
pub const BudgetKind = types.BudgetKind;
pub const BudgetRow = types.BudgetRow;
pub const CardTotal = types.CardTotal;
pub const Chart = types.Chart;
pub const ChartRow = types.ChartRow;
pub const Choice = types.Choice;
pub const Choices = types.Choices;
pub const Closed = types.Closed;
pub const Done = types.Done;
pub const Figures = types.Figures;
pub const FromError = types.FromError;
pub const Group = types.Group;
pub const GroupChoice = types.GroupChoice;
pub const GroupSpec = types.GroupSpec;
pub const Inactive = types.Inactive;
pub const Installments = types.Installments;
pub const ItemSpec = types.ItemSpec;
pub const Launch = types.Launch;
pub const Launched = types.Launched;
pub const Line = types.Line;
pub const Month = types.Month;
pub const MonthTotal = types.MonthTotal;
pub const Project = types.Project;
pub const ProjectCard = types.ProjectCard;
pub const ProjectGroup = types.ProjectGroup;
pub const ProjectItem = types.ProjectItem;
pub const ProjectSpec = types.ProjectSpec;
pub const Projects = types.Projects;
pub const Purchase = types.Purchase;
pub const Show = types.Show;
pub const Side = types.Side;
pub const Spend = types.Spend;
pub const Statement = types.Statement;
pub const StatementAccount = types.StatementAccount;
pub const Sums = types.Sums;
pub const View = @import("infrastructure/http/wire/view_wire.zig").View;
