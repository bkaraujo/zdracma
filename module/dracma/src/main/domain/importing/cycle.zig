//! The days of closing and of payment an invoice shows, against those of the account of the card: it fills those the
//! account lacks, and tells when they are not the ones it has.
const documents = @import("domain/importing/document.zig");
const chart = @import("domain/ledger/chart.zig");

/// `fill`: the account lacks a day, or both, and has no other; `same`: it has these; `differs`: it has others.
pub const State = enum { fill, same, differs };
/// The days of the month the invoice shows, and how they stand against those of the account.
pub const Cycle = struct { closing_day: u8, due_day: u8, state: State };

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
