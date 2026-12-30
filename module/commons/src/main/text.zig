//! Typed and imported text: lengths in code points, Unicode spaces, Latin letters without their accents or in capitals.
//!
//! The public API of `text`: the files of `text/` are private.
const lengths = @import("text/length.zig");
pub const cut = lengths.cut;
pub const length = lengths.length;
const letters = @import("text/letters.zig");
pub const compose = letters.compose;
pub const normalize = letters.normalize;
pub const upper = letters.upper;
const spaces = @import("text/spaces.zig");
pub const isBlank = spaces.isBlank;
pub const strip = spaces.strip;
