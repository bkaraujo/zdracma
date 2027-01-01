//! The types of `screens/dialog/entry_edit`. The functions are in the other files of the directory; a type names the
//! ones that are its methods.
const std = @import("std");

const date = @import("commons/time.zig").date;
const lines = @import("domain/ledger.zig").transaction.lines;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const entry_edit = @import("infrastructure/ui/screens/dialog/entry_edit/entry_edit.zig");
const row_of = @import("infrastructure/ui/screens/dialog/entry_edit/row.zig");
const dropdowns = @import("infrastructure/ui/widgets.zig").dropdown;
const editors = @import("infrastructure/ui/widgets.zig").editor;
const pickers = @import("infrastructure/ui/widgets.zig").picker;

/// A line as it is edited. Nothing here points into the ledger, which may be read again while the drawer is open.
pub const Row = struct {
    /// Its memo is in `memo`: here only whether there was one (`kept`).
    line: lines.Line,
    from: ?Id,
    to: ?Id,
    day: date.Date,
    /// The year it shows in while the drawer edits: that of its day when it began, so that a line does not leave the
    /// panel as its day goes to another year.
    year: u16,
    cents: i64,
    installment: editors.Editor,
    memo: editors.Editor,
    lists: [3]dropdowns.Dropdown,
    /// Of a closed month: shown, sent as it was.
    locked: bool,

    pub const init = row_of.init;
    pub const kept = row_of.kept;
    pub const deinit = row_of.deinit;
};

/// Saída, Entrada and Projeto of a row.
pub const List = enum(u2) { from, to, project };

/// The edit of the drawer between frames: copies of the entry's fields, written only by Salvar.
pub const Edit = struct {
    gpa: std.mem.Allocator,
    /// The entry edited; null when the drawer only shows it.
    id: ?Id = null,
    title: editors.Editor,
    note: editors.Editor,
    realized: bool = true,
    installed: bool = false,
    rows: std.ArrayList(Row) = .empty,
    picker: pickers.Picker = .{},
    /// The row whose day the calendar picks.
    picking: usize = 0,

    pub const init = entry_edit.init;
    pub const deinit = entry_edit.deinit;
    pub const editing = entry_edit.editing;
    pub const clear = entry_edit.clear;
    pub const start = entry_edit.start;
    pub const drop = entry_edit.drop;
    pub const add = entry_edit.add;
    pub const reveal = entry_edit.reveal;
    pub const dismiss = entry_edit.dismiss;
    pub const header = entry_edit.header;
    pub const cells = entry_edit.cells;
    pub const popups = entry_edit.popups;
    pub const save = entry_edit.save;
};

/// What a list offers: the options and the id of each.
pub const Choices = struct { options: []const dropdowns.Option, ids: []const ?Id, levels: bool = false };
