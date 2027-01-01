//! The notices of what was done (toasts): a few lines over the screen, along the top or the bottom of the window, each
//! gone when its time is over or when its "x" is clicked; the line at its foot shrinks to the left as the time goes.
//! They hold no focus. Describe them last, at the root, after any dialog, so that they show over it.
//!
//! The interface of `widgets/toast/`, read as `widgets.toast`.
const types = @import("infrastructure/ui/widgets/toast/types.zig");
pub const Note = types.Note;
pub const Place = types.Place;
pub const Toasts = types.Toasts;
pub const capacity = types.capacity;
pub const max = types.max;
