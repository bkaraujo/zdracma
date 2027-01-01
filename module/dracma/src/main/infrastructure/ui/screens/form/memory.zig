//! Memória de cálculo: what a value of a report is made of. Its figures, one per line down to the value itself, and
//! the transactions behind it. Shown in the side panel of detail (`panel`), the one style every screen uses to detail
//! a value at the right; a screen that shows only the transactions (Evolução) builds the panel with `begin`, `entries`
//! and `end`. A click on a transaction opens its drawer, the same as the statement's.
//!
//! The interface of `screens/form/memory/`, for the rest of `screens/`.
const memory = @import("infrastructure/ui/screens/form/memory/memory.zig");
pub const begin = memory.begin;
pub const end = memory.end;
pub const entries = memory.entries;
pub const lines = memory.lines;
pub const panel = memory.panel;
pub const widthIn = memory.widthIn;
const types = @import("infrastructure/ui/screens/form/memory/types.zig");
pub const Line = types.Line;
pub const Listed = types.Listed;
pub const View = types.View;
