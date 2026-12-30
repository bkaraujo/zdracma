//! The type of `serializer/output`. The functions are in `output.zig`; the type names the ones that are its methods.
const std = @import("std");

const outputs = @import("serializer/output/output.zig");

/// The text the printer of a format wrote so far, in memory of `a`. It has no `deinit`: whoever gives the allocator frees
/// `text`.
pub const Output = struct {
    a: std.mem.Allocator,
    text: std.ArrayList(u8) = .empty,

    pub const add = outputs.add;
    pub const print = outputs.print;
    pub const line = outputs.line;
};
