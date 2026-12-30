//! The type of `process/signals`. The functions are in `signals.zig`.

/// The system did not block the signals or open their descriptor.
pub const Error = error{SystemResources};
