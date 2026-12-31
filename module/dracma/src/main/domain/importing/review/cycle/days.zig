//! The days of closing and of payment of a card.
const documents = @import("domain/importing/document.zig");
const types = @import("domain/importing/review/cycle/types.zig");
const Cycle = types.Cycle;
const chart = @import("domain/ledger.zig").chart;

/// Whether the document may go into an account of that type: an invoice only into a card.
pub fn fits(account: *const chart.Account, document: documents.Document) bool {
    return document.kind == .statement or account.type == .credit;
}

/// Null when the document shows no days.
pub fn of(account: *const chart.Account, document: documents.Document) ?Cycle {
    const closing = document.closing orelse return null;
    const due = document.due orelse return null;
    var result: Cycle = .{ .closing_day = closing.day, .due_day = due.day, .state = .fill };
    const has_closing = account.closing_day orelse result.closing_day;
    const has_due = account.due_day orelse result.due_day;
    if (has_closing != result.closing_day or has_due != result.due_day) {
        result.state = .differs;
    } else if (account.closing_day != null and account.due_day != null) result.state = .same;
    return result;
}

/// The account with the days it lacked; null when there is nothing to fill.
pub fn filled(account: *const chart.Account, cycle: ?Cycle) ?chart.Account {
    const found = cycle orelse return null;
    if (found.state != .fill) return null;
    var result = account.*;
    result.closing_day = found.closing_day;
    result.due_day = found.due_day;
    return result;
}
