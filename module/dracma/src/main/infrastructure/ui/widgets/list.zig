//! A list that only describes the rows in sight: `begin` says which rows to describe (each a part keyed by its index,
//! `row` pixels high), `end` closes it. The wheel over it scrolls; the offset is the app's (`Scroll`), so the list keeps
//! its place across frames. With `bar`, a scroll bar always in sight at its right (the rows leave it room): its thumb
//! shows which rows are in sight, the whole track when all fit, and a click or a drag on it moves the list.
//!
//! The interface of `widgets/list/`, read as `widgets.list`.
const list = @import("infrastructure/ui/widgets/list/list.zig");
pub const bar_width = list.bar_width;
pub const begin = list.begin;
pub const end = list.end;
pub const endBar = list.endBar;
pub const reveal = list.reveal;
pub const thumbOf = list.thumbOf;
const types = @import("infrastructure/ui/widgets/list/types.zig");
pub const Options = types.Options;
pub const Range = types.Range;
pub const Rows = types.Rows;
pub const Scroll = types.Scroll;
