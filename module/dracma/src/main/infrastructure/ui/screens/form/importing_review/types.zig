//! The types of `screens/form/importing_review`. The functions are in the other files of the directory; a type names
//! the ones that are its methods.
const documents = @import("domain/importing.zig").document;
const Document = documents.Document;
const reviews = @import("domain/importing.zig").review;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const importing_review = @import("infrastructure/ui/screens/form/importing_review/importing_review.zig");
const dropdowns = @import("infrastructure/ui/widgets.zig").dropdown;
const editors = @import("infrastructure/ui/widgets.zig").editor;

/// What is done with a line: imported or not, and into which category.
pub const Choice = struct { include: bool, category: ?Id };

/// The account chosen, the review of the lines into it and what is done with each.
pub const Chosen = struct { account: Id, review: reviews.Review, choices: []Choice };

/// What is typed and chosen on the lines themselves: each line's description, and the list of categories of the line
/// whose field is open.
pub const Edits = struct {
    descriptions: []editors.Editor = &.{},
    category: dropdowns.Dropdown,
    /// The line (its place in the review) whose list is open.
    open: usize = 0,
};

/// What was pressed on the review.
pub const Pressed = union(enum) { none, change, import: Chosen, account: Id };

/// What the review shows: the document, its file and the account chosen, when one is.
pub const Shown = struct {
    document: Document,
    file: []const u8,
    chosen: ?Chosen,
    accept: *bool,
    edits: *Edits,
};

/// Rows of parts side by side, in a column of `room` pixels: what does not fit the row goes to the next.
pub const Fitting = struct {
    room: i32,
    gap: i32,
    used: i32 = 0,
    row: usize = 0,

    pub const begin = importing_review.begin;
    pub const place = importing_review.place;
};

/// The accounts of income and expense without subaccounts that are not frozen, in the order of the chart, and their
/// paths as options of a list.
pub const Offered = struct { ids: []const Id, options: []const dropdowns.Option };

/// What the table shows and changes: the lines with their choices, what is typed on them and the categories offered.
pub const Lines = struct { chosen: Chosen, edits: *Edits, offered: Offered };

/// What the foot was pressed for.
pub const Foot = enum { none, cancel, import };
