//! Where the calls that wait on the network or the database run, off the thread that draws the window: one at a time,
//! in the order asked, so that they never run over one another. A job does its call in `work`, on the other thread, and
//! takes the answer to the app in `land`, on the thread of the window, when the app drains the runner. Without a pool
//! the jobs wait to be stepped by hand (`step`), as the tests do.
//!
//! The interface of `shell/runner/`, read as `shell.runner`.
const asking = @import("infrastructure/ui/shell/runner/asking.zig");
pub const Ask = asking.Ask;
const types = @import("infrastructure/ui/shell/runner/types.zig");
pub const Queues = types.Queues;
pub const Runner = types.Runner;
pub const Wake = types.Wake;
