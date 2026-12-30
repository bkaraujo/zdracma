//! How the rows of a query are read, in place: a row is the body of a `DataRow` in the read buffer.
const std = @import("std");

const driver = @import("persistence/driver/types.zig");

pub fn next(port: *driver.Connection) anyerror!?[]const u8 {
    const types = @import("persistence/provider/postgresql/types.zig");
    const self = types.PgConnection.of(port);

    const messages = @import("persistence/provider/postgresql/messages.zig");
    while (true) {
        const message = try messages.receive(self);
        switch (message.tag) {
            'D' => return message.body,
            'Z' => {
                messages.ready(self, message.body);
                return null;
            },
            'E' => {
                const failure = messages.refused(self, message.body);
                try messages.drain(self);
                return failure;
            },
            else => {},
        }
    }
}

/// `row` has the column count, then each value after its length.
pub fn cell(row: []const u8, column: usize) ?[]const u8 {
    var at: usize = 2;
    var index: usize = 0;
    while (at + 4 <= row.len) : (index += 1) {
        const length = std.mem.readInt(i32, row[at..][0..4], .big);
        at += 4;
        if (index == column) return if (length < 0) null else row[at..][0..@intCast(length)];
        if (length > 0) at += @intCast(length);
    }
    return null;
}
