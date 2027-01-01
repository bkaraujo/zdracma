//! The types of `screens/form/budget`. The functions are in `budget.zig`; a type names the ones that are its methods.
const planning = @import("application/budget.zig").planning;
const Plan = planning.Budget;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const contexts = @import("infrastructure/ui/screens/context.zig");
const budget_of = @import("infrastructure/ui/screens/form/budget/budget.zig");
const cell = @import("infrastructure/ui/widgets.zig").cell;
const grids = @import("infrastructure/ui/widgets.zig").grid;

const Money = @FieldType(Plan, "total");

/// The month of an account being edited, in the year it was opened in.
pub const Edit = struct { account: Id, year: u16, cell: cell.Editing };

/// The screen between frames: the cell being edited (null for none), its report and its dialog.
pub const Budget = struct {
    scroll: grids.Scroll = .{},
    editing: ?Edit = null,
    /// Why a click or an edit set nothing.
    said: contexts.Note = .{},
    /// The plan of the year and what was realized.
    report: @import("infrastructure/ui/screens/form/reported.zig").Reported,
    /// Copiar realizado and Limpar ask first.
    write: @import("infrastructure/ui/screens/dialog/budget_write.zig").Write = .{},
    /// The groups closed in the table.
    folding: grids.Folding,

    pub const init = budget_of.init;
    pub const deinit = budget_of.deinit;
    pub const build = budget_of.build;
    pub const overlays = budget_of.overlays;
};

/// The figures of a row of the grid.
pub const Figures = struct { months: [12]Money, total: Money, before: Money };
