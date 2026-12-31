//! The types of `importing/review`.
const documents = @import("domain/importing/document.zig");
const ParsedLine = documents.ParsedLine;
const history = @import("domain/importing/history.zig");
const cycles = @import("domain/importing/review/cycle.zig");
const targets = @import("domain/importing/review/targets.zig");
const view_of = @import("domain/importing/review/view.zig");
const rules = @import("domain/importing/rule.zig");
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;

/// Only a `new` line may be written; a `duplicate` is already in the account, a `closed` one is of a closed month.
pub const Status = enum { new, duplicate, closed };

/// Where the category of a line came from; `none` when it has no category.
pub const Source = enum { rule, history, none };

/// A line of the document, whether it may be imported, and what is proposed for it.
pub const Line = struct {
    parsed: ParsedLine,
    status: Status,
    category: ?Id,
    source: Source,
    suggestion: history.Suggestion,
    /// The rule of the name, whose description and note the line takes; its category too, when `source` says so.
    rule: ?rules.Rule = null,
    /// Only for a new credit.
    targets: []const targets.Target,

    pub const described = view_of.described;
    pub const note = view_of.note;
    pub const prefix = view_of.prefix;
};

/// The document against `account`, its lines in the order of the file; `cycle` is null when it shows no days.
pub const Review = struct { account: Id, lines: []const Line, cycle: ?cycles.Cycle = null };
