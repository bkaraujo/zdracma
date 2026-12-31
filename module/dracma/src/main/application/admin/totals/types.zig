//! The types of `admin/totals`. The functions are in `shown.zig`.

/// What a recalculation did: the ledgers checked, and the sums of an account in a month that differed from the legs.
pub const Recount = struct { ledgers: u32 = 0, fixed: u32 = 0 };

/// A local moment, `DD/MM/YYYY HH:MM`.
pub const Moment = [16]u8;

/// A recalculation that ended.
pub const Done = struct { found: Recount, at: Moment, lasted_ms: i64 };

/// The last recalculation, ready to show.
pub const Shown = struct {
    when: []const u8,
    ledgers: []const u8,
    fixed: []const u8,
    duration: []const u8,
    /// Some sum was wrong.
    wrong: bool,
};
