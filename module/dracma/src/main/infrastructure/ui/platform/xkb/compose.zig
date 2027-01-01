//! The dead keys and the Compose sequences (`~` then `a` types `ã`), from the Compose files of X: a line
//! `<dead_tilde> <a> : "ã" atilde` per sequence, `include "<path>"` with `%L` (the file of the locale), `%H` (the home)
//! and `%S` (the system's directory). The table is the files read, sorted by sequence; the state follows the keys
//! typed, as libxkbcommon's `xkb_compose_state`: a modifier is let through, a key that starts or goes on with a
//! sequence types nothing yet, the last one types the sequence's text, and one that fits none cancels it.
//!
//! The interface of `platform/xkb/compose/`, for the rest of `platform/`.
const compose = @import("infrastructure/ui/platform/xkb/compose/compose.zig");
pub const localeFile = compose.localeFile;
const types = @import("infrastructure/ui/platform/xkb/compose/types.zig");
pub const Places = types.Places;
pub const State = types.State;
pub const Status = types.Status;
pub const Table = types.Table;
pub const max_keys = types.max_keys;
