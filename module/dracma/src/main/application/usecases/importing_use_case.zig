//! Use cases of the importing (review, rules, history, confirmation of a document) context. None yet: they come with the screens that need them.
const ledgers = @import("domain/ledger/ledger.zig");

/// Holds the place of the use cases to come: it does nothing yet.
pub const ImportingUseCase = struct {
    ledger: *ledgers.Ledger,
};
