//! `Channel`: a log destination, one finished line per `write`. Any type can make one: keep its state behind `context`
//! and give `write` as a function. The logger does not own the channel: whoever made it keeps it alive until it is
//! removed from the logger (`logger.removeChannel`).

/// Receives the `context` of the channel and a line without its line break, which is only valid during the call.
pub const WriteFn = *const fn (context: ?*anyopaque, line: []const u8) void;

/// A destination as the logger holds it: `context` is the state of who made it, null when it has none.
pub const Channel = struct {
    context: ?*anyopaque = null,
    write_fn: WriteFn,

    pub fn write(self: Channel, line: []const u8) void {
        self.write_fn(self.context, line);
    }

    pub fn same(self: Channel, other: Channel) bool {
        return self.context == other.context and self.write_fn == other.write_fn;
    }
};
