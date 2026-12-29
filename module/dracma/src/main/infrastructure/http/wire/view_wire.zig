//! What the screens open show, sent with the answer of a change that was kept, so that the client does not ask for it.

/// The field of a change that names the views: their paths, separated by spaces.
pub const field = "x-dracma-views";

/// What `GET /api/v1/ledgers/{ledger}` and `path` (its query included) answers after the change: `body`, as it comes there.
pub const View = struct {
    path: []const u8 = "",
    body: []const u8 = "",
    pub const protobuf = .{ .path = .{ 1, .string }, .body = 2 };
};
