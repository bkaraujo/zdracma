//! The files of the banks: `reader` turns one into the `Document` the domain reviews.
//!
//! The public API of `importing`: the files of `infrastructure/importing/` are private, and the build refuses them to
//! the rest of the code (`layer`).
pub const reader = @import("infrastructure/importing/reader.zig");
