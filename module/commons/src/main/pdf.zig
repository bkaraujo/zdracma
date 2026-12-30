//! The text of a PDF, page by page, in lines of cells: what a table shows, each value with where it stands, in points.
//!
//! The public API of `pdf`: the files of `pdf/` are private.
const budget = @import("pdf/budget/types.zig");
pub const Limits = budget.Limits;
const encryption = @import("pdf/encryption/types.zig");
pub const Error = encryption.Error;
const reader = @import("pdf/page/reader.zig");
pub const read = reader.read;
pub const readWithin = reader.readWithin;
const page = @import("pdf/page/types.zig");
pub const Cell = page.Cell;
pub const Line = page.Line;
