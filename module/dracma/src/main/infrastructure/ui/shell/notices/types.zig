//! The types of `shell/notices`. The functions are in `notices.zig`; a type names the ones that are its methods.
const notices = @import("infrastructure/ui/shell/notices/notices.zig");

/// The words of the last change; empty when it needs no notice (the ledger made, a transaction held).
pub const Notice = struct {
    buffer: [80]u8 = undefined,
    len: u8 = 0,

    pub const set = notices.set;
    pub const text = notices.text;
    pub const of = notices.of;
    pub const said = notices.said;
    pub const fill = notices.fill;
};
