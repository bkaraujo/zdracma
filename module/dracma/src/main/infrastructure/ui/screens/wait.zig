//! A dialog that stays while the change it asked is on its way to where the ledger is kept.
const Refusal = @import("domain/shared.zig").refusal.Refusal;
const Context = @import("infrastructure/ui/screens/context.zig").Context;
const books = @import("infrastructure/ui/shell.zig").book;

/// The change a dialog waits for: `ticket` is its number in the book (`Book.sent`), null when it waits for none.
pub const Wait = struct {
    ticket: ?u32 = null,

    /// After asking for a change that was not refused: true when it is on its way, and the answer comes by `take`.
    pub fn hold(self: *Wait, context: *const Context, refused: ?Refusal) bool {
        if (refused != null or !context.book.writing()) return false;
        self.ticket = context.book.sent;
        return true;
    }

    /// How the change held ended, once.
    pub fn take(self: *Wait, context: *const Context) ?books.Answer {
        const ticket = self.ticket orelse return null;
        const answer = context.book.take(ticket) orelse return null;
        self.ticket = null;
        return answer;
    }
};
