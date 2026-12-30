//! Messages with their placeholders filled.
const std = @import("std");
const Writer = std.Io.Writer;

const types = @import("i18n/message/types.zig");

/// `template` with each `{name}` replaced by its argument; one without argument stays as written.
pub fn fill(w: *Writer, file: []const u8, template: []const u8, args: []const types.Arg) Writer.Error!void {
    var rest = template;
    while (std.mem.indexOfScalar(u8, rest, '{')) |open| {
        const close = std.mem.indexOfScalarPos(u8, rest, open, '}') orelse break;
        try w.writeAll(rest[0..open]);
        if (argument(args, rest[open + 1 .. close])) |value| try value.write(w, file) else try w.writeAll(rest[open .. close + 1]);
        rest = rest[close + 1 ..];
    }
    try w.writeAll(rest);
}

fn argument(args: []const types.Arg, name: []const u8) ?types.Value {
    for (args) |arg| {
        if (std.mem.eql(u8, arg.name, name)) return arg.value;
    }
    return null;
}

/// The value as the language of the message file `file` writes it.
pub fn write(self: types.Value, w: *Writer, file: []const u8) Writer.Error!void {
    const format = @import("i18n/format/format.zig");
    switch (self) {
        .text => |value| try w.writeAll(value),
        .number => |value| try format.integer(w, file, value),
        .plain => |value| try w.print("{d}", .{value}),
        .code => |value| try w.print("{d:0>2}", .{value}),
        .amount => |cents| try format.amount(w, file, cents),
        .money => |value| try format.money(w, file, value),
        .date => |value| try format.date(w, file, value),
        .year_month => |value| try format.yearMonth(w, file, value),
    }
}
