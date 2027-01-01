//! The types of `screens/dialog/budget_write`. The functions are in the other files of the directory; a type names the
//! ones that are its methods.
const budget_write = @import("infrastructure/ui/screens/dialog/budget_write/budget_write.zig");

/// The two writes of a whole year: the year before copied over it, or all of it cleared.
pub const Kind = enum { copy, clear };

/// The dialog and the write it sent, which may still be on its way.
pub const Write = struct {
    /// Which write was asked: the dialog confirms it first.
    confirming: ?Kind = null,
    /// The one sent and its year, told only once it is kept.
    asked: Kind = .copy,
    year: u16 = 0,
    wait: @import("infrastructure/ui/screens/wait.zig").Wait = .{},

    pub const sent = budget_write.sent;
    pub const answered = budget_write.answered;
    pub const build = budget_write.build;
};
