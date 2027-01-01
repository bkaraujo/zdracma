//! The ledger as the use cases reach it. `ChangeUseCase`: the changes the screens ask of it, written through `LedgerBook`.
//! The ports of where it lives: `LedgerStore`, the ledger chosen whole; `LedgerParts`, what a screen of it shows (`Part`);
//! `SharedLedger`, the one the clients of the server share, with its version.
//!
//! The public API of `ledger` in the application: the files of `application/ledger/` are private, and the build refuses
//! them to the rest of the code (`layer`).
const book = @import("application/ledger/book.zig");
pub const LedgerBook = book.LedgerBook;
const change = @import("application/ledger/change.zig");
pub const ChangeUseCase = change.ChangeUseCase;
const parts = @import("application/ledger/parts.zig");
pub const LedgerParts = parts.LedgerParts;
const shared = @import("application/ledger/shared.zig");
pub const Listed = shared.Listed;
pub const Loaded = shared.Loaded;
pub const Part = shared.Part;
pub const SharedLedger = shared.SharedLedger;
const store = @import("application/ledger/store.zig");
pub const LedgerStore = store.LedgerStore;
