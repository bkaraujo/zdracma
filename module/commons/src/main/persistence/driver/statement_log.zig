//! What the log says of a statement sent to the server: its SQL at `trace`; at `verbose`, the SQL and its parameters in
//! the same line. A password, or its hash, never goes: neither quoted in the SQL nor as a parameter.

const std = @import("std");
const Writer = std.Io.Writer;

const module_name: []const u8 = "persistence.driver";

pub const label_max = 64;
/// Bytes shown of a parameter: one of kilobytes (a list, a document) must not take the line from the others.
const param_max = 128;

/// One line for the statement, at the most detailed level in force.
pub fn sent(sql: []const u8, params: []const ?[]const u8) void {
    const logger = @import("logger.zig");
    if (logger.enabled(.verbose, module_name)) {
        return logger.verbose(module_name, "sql: {f} params: {f}", .{ Sql{ .text = sql }, Params{ .sql = sql, .values = params } });
    }
    logger.trace(module_name, "sql: {f}", .{Sql{ .text = sql }});
}

/// The start of a statement, up to the first quote. What is quoted may be the name of a user (the role of a CPF) or a
/// password.
pub fn labelOf(sql: []const u8) []const u8 {
    return beforeQuote(sql)[0..@min(beforeQuote(sql).len, label_max)];
}

fn beforeQuote(sql: []const u8) []const u8 {
    return sql[0 .. std.mem.findAny(u8, sql, "\"'") orelse sql.len];
}

/// The SQL in one line; one that quotes a password stops at its first quote.
const Sql = struct {
    text: []const u8,

    pub fn format(self: Sql, w: *Writer) Writer.Error!void {
        if (std.ascii.findIgnoreCase(self.text, "password '") == null) return flat(w, self.text);
        try flat(w, beforeQuote(self.text));
        try w.writeAll("***");
    }
};

/// `[$1='a', $2=null]`; all hidden in a statement that handles a password or a hash of one.
const Params = struct {
    sql: []const u8,
    values: []const ?[]const u8,

    pub fn format(self: Params, w: *Writer) Writer.Error!void {
        const secret = std.ascii.findIgnoreCase(self.sql, "password") != null or std.ascii.findIgnoreCase(self.sql, "_hash") != null;
        try w.writeByte('[');
        for (self.values, 1..) |param, number| {
            if (number > 1) try w.writeAll(", ");
            try w.print("${d}=", .{number});
            if (secret) try w.writeAll("***") else try value(w, param);
        }
        try w.writeByte(']');
    }
};

fn value(w: *Writer, param: ?[]const u8) Writer.Error!void {
    const text = param orelse return w.writeAll("null");
    var end = @min(text.len, param_max);
    // Not in the middle of a character.
    while (end > 0 and end < text.len and text[end] & 0xC0 == 0x80) end -= 1;
    try w.writeByte('\'');
    try flat(w, text[0..end]);
    try w.writeByte('\'');
    if (end < text.len) try w.print("... ({d} bytes)", .{text.len});
}

/// Each run of spaces, line breaks and control characters as one space: a value cannot forge a line of the log.
fn flat(w: *Writer, text: []const u8) Writer.Error!void {
    var spaced = false;
    for (text) |byte| {
        const blank = byte == ' ' or std.ascii.isControl(byte);
        if (!blank) try w.writeByte(byte) else if (!spaced) try w.writeByte(' ');
        spaced = blank;
    }
}
