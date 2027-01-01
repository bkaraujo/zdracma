//! The methods of `Load`.
const types = @import("infrastructure/ui/shell/app/types.zig");
const Load = types.Load;

pub fn work(self: *Load) void {
    self.found = self.library.open(self.id);
}

pub fn land(self: *Load) void {
    const sought = self.app.loading orelse return;
    if (sought.turn != self.turn) return;
    self.app.forgetLoaded();
    self.app.loaded = .{ .id = self.id, .book = self.found };
    // The app's from now on.
    self.found = error.NotRead;
}

pub fn deinit(self: *Load) void {
    var book = self.found catch return;
    book.close();
}
