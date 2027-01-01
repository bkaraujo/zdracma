//! Importação as the screens show it: `ImportingUseCase`, the prefixes; `review`, the lines of a document against an account,
//! and the queue of conflicts.
//!
//! The public API of `importing` in the application: the files of `application/importing/` are private, and the build
//! refuses them to the rest of the code (`layer`).
const prefixes = @import("application/importing/prefixes.zig");
pub const ImportingUseCase = prefixes.ImportingUseCase;
pub const Prefix = prefixes.Prefix;
pub const part = prefixes.part;
pub const review = @import("application/importing/review.zig");
