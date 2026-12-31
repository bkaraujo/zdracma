//! The types of `i18n/message`: what fills a message, and the lines of a message file. The functions are in the other files
//! of the directory; a type names the ones that are its methods.
const std = @import("std");

const lines = @import("i18n/message/entries.zig");
const template = @import("i18n/message/template.zig");
const Money = @import("money.zig").Money;
const date = @import("time.zig").date;

/// What fills a placeholder. `plain` is a number without separator of thousands, `code` also with two digits at
/// least; `amount` is money without symbol.
pub const Value = union(enum) {
    text: []const u8,
    number: i64,
    plain: u32,
    code: u32,
    amount: u64,
    money: Money,
    date: date.Date,
    year_month: date.YearMonth,

    pub const write = template.write;
};

/// What fills the placeholder `{name}` of a message.
pub const Arg = struct { name: []const u8, value: Value };

/// A key and its message, both slices of the file.
pub const Pair = struct { []const u8, []const u8 };

/// One line of a message file, both sides slices of the file.
pub const Entry = struct { key: []const u8, value: []const u8 };

/// The `key=value` lines of a file; blank ones and those starting with `#` are comments.
pub const Entries = struct {
    lines: std.mem.SplitIterator(u8, .scalar),

    pub const init = lines.init;
    pub const next = lines.next;
};

/// `value` is the one of the first line with the key; `repeated`, whether another line has it too.
pub const Message = struct { value: []const u8, repeated: bool = false };

/// The messages of a file by key, in its order.
pub const Index = std.array_hash_map.String(Message);
