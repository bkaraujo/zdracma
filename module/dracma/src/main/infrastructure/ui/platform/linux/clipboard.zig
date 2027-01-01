//! The clipboard, through `wl_data_device`: what the app copies is offered as text (`copy`) and written to whoever
//! asks for it; what the app pastes (`paste`) is the text of the selection, read from a pipe the driver watches
//! (`pasteData`, `pasteDone`). Dragging and dropping is not taken: an offer that comes with it is let go.
//!
//! The interface of `platform/linux/clipboard/`, for the rest of `platform/`.
const clipboards = @import("infrastructure/ui/platform/linux/clipboard/clipboard.zig");
pub const copy = clipboards.copy;
pub const deadline = clipboards.deadline;
pub const deinit = clipboards.deinit;
pub const most = clipboards.most;
pub const onDevice = clipboards.onDevice;
pub const onOffer = clipboards.onOffer;
pub const onSource = clipboards.onSource;
pub const paste = clipboards.paste;
pub const pasteData = clipboards.pasteData;
pub const pasteDone = clipboards.pasteDone;
pub const patience_ms = clipboards.patience_ms;
pub const tick = clipboards.tick;
pub const whole = clipboards.whole;
const types = @import("infrastructure/ui/platform/linux/clipboard/types.zig");
pub const Clipboard = types.Clipboard;
pub const Files = types.Files;
