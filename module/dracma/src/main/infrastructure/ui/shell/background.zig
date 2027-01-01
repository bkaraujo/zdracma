//! The threads of the calls that wait, one for each queue of `runner.Queues`, and the event that wakes the loop of the
//! window when one of them ends. On Linux; where it cannot be had, the calls are made on the thread of the window.
//!
//! The interface of `shell/background/`, for the rest of `shell/` and for `shell.zig`, which gives it out.
const types = @import("infrastructure/ui/shell/background/types.zig");
pub const Background = types.Background;
