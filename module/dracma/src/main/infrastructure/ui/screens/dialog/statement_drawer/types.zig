//! The types of `screens/dialog/statement_drawer`. The functions are in the other files of the directory; a type names
//! the ones that are its methods.
const drawers = @import("application/entries.zig").drawer;
const model = @import("domain/ledger.zig").transaction;
const Transaction = model.Transaction;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const contexts = @import("infrastructure/ui/screens/context.zig");
const edits = @import("infrastructure/ui/screens/dialog/entry_edit.zig");
const removals = @import("infrastructure/ui/screens/dialog/entry_removal.zig");
const statement_drawer = @import("infrastructure/ui/screens/dialog/statement_drawer/statement_drawer.zig");
const reported = @import("infrastructure/ui/screens/form/reported.zig");
const waits = @import("infrastructure/ui/screens/wait.zig");
const dropdowns = @import("infrastructure/ui/widgets.zig").dropdown;

/// The drawer between frames: the entry shown, how far it came in, its edit and the report it shows.
pub const Drawer = struct {
    /// The entry shown; null when closed.
    shown: ?Id = null,
    /// When it began to come in, or to go (`Context.now`); null until the frame that first draws it.
    since: ?i64 = null,
    leaving: bool = false,
    /// The year whose lines show: the period's when it opens; the first the entry has when it has none in it.
    year: u16 = 0,
    years: dropdowns.Dropdown,
    /// How far its body is scrolled, physical pixels.
    scroll: i32 = 0,
    said: contexts.Note = .{},
    wait: waits.Wait = .{},
    /// The notice of the change on its way, and whether it is the edit's.
    asked: struct { notice: []const u8 = "", edit: bool = false } = .{},
    edit: edits.Edit,
    report: reported.Reported,

    /// What the top of the drawer works with: the entry, its report and the dialog that Excluir opens.
    pub const Target = struct { found: *const Transaction, view: *const drawers.Sheet, removal: *removals.Removal };

    /// The entry and its report, the years its lines fall in (it has at least one) with their labels, and the one
    /// shown.
    pub const Shown = struct {
        found: *const Transaction,
        view: *const drawers.Sheet,
        labels: []const dropdowns.Option,
        at: usize,
        year: u16,
    };

    pub const init = statement_drawer.init;
    pub const deinit = statement_drawer.deinit;
    pub const show = statement_drawer.show;
    pub const open = statement_drawer.open;
    pub const close = statement_drawer.close;
    pub const wake = statement_drawer.wake;
    pub const presence = statement_drawer.presence;
    pub const build = statement_drawer.build;
    pub const header = statement_drawer.header;
    pub const save = statement_drawer.save;
    pub const reverse = statement_drawer.reverse;
    pub const popups = statement_drawer.popups;
};
