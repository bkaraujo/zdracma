//! Use cases of the ledger context (chart, transactions, installments, reversal, closing). The first one is the closing.
const ledgers = @import("domain/ledger/ledger.zig");
const date = @import("domain/shared/date.zig");

pub const LedgerUseCase = struct {
    ledger: *ledgers.Ledger,

    /// Closing another month moves the limit; null reopens.
    pub fn close(self: LedgerUseCase, period: ?date.YearMonth) void {
        self.ledger.close(period);
    }
};
