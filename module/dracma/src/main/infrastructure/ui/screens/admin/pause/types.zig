//! The types of `screens/admin/pause`. The functions are in `pause.zig`; a type names the ones that are its methods.
const pauses = @import("infrastructure/ui/screens/admin/pause/pause.zig");
const requests = @import("infrastructure/ui/screens/admin/requests.zig");
const editors = @import("infrastructure/ui/widgets.zig").editor;
const toasts = @import("infrastructure/ui/widgets.zig").toast;

/// What the card keeps between frames: the seconds as typed and what was refused.
pub const Pause = struct {
    seconds: editors.Editor,
    said: toasts.Note = .{},
    /// The pause being kept.
    asking: requests.Asking,

    pub const init = pauses.init;
    pub const deinit = pauses.deinit;
    pub const show = pauses.show;
};
