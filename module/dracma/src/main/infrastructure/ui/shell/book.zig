//! The ledger of this device on disk: loaded from the snapshot and the journal; each change is a list of events,
//! written to the journal (one `sync`) and only then applied. A new ledger starts with its five roots. In the
//! standalone mode the ledger is the one chosen, in the database (`attach`): each change is applied, then kept by the
//! store; what the store refuses is answered to the screen as a refusal and undone: the ledger is read again or, when
//! that fails too, put back as it was, and then no change is taken until it is read. The texts of a frame point into the
//! replica, so the one that takes its place waits for the start of the next frame (`renew`).
//!
//! The interface of `shell/book/`, read as `shell.book`.
const books = @import("infrastructure/ui/shell/book/book.zig");
pub const damaged = books.damaged;
const types = @import("infrastructure/ui/shell/book/types.zig");
pub const Answer = types.Answer;
pub const Attached = types.Attached;
pub const Book = types.Book;
pub const Library = types.Library;
pub const Record = types.Record;
pub const Stamp = types.Stamp;
pub const unread = types.unread;
