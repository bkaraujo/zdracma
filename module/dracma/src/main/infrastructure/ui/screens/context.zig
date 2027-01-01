//! What every screen gets on each frame: the book, the period of the top bar, today, the top bar's action and the
//! search; and small helpers to show money and names.
//!
//! The interface of `screens/context/`, for the rest of `screens/`.
const date = @import("commons/time.zig").date;
pub const day = date.text;
const context = @import("infrastructure/ui/screens/context/context.zig");
pub const cents = context.cents;
pub const months = context.months;
pub const percent = context.percent;
pub const share = context.share;
pub const short = context.short;
const types = @import("infrastructure/ui/screens/context/types.zig");
pub const Context = types.Context;
pub const Note = @import("infrastructure/ui/widgets.zig").toast.Note;
