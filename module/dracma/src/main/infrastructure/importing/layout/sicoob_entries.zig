//! The lines of a statement of Sicoob read one by one: a day opens an entry; a value alone goes to the last one still
//! without it, or else waits for the next; a sign alone goes to the last one still without it; any other line tells more
//! of the last.
//!
//! The interface of `importing/layout/sicoob_entries/`, for the rest of `importing/`.
const sicoob_entries = @import("infrastructure/importing/layout/sicoob_entries/sicoob_entries.zig");
pub const read = sicoob_entries.read;
const types = @import("infrastructure/importing/layout/sicoob_entries/types.zig");
pub const Entry = types.Entry;
