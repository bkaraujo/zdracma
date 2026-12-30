//! Internationalization: the visible text is out of the code, one file of `key=value` lines per language, with
//! named placeholders (`{name}`). The `format.*` keys say how the language writes money and dates. The files are
//! outside the binary. Both languages must have the same keys, each with the same placeholders: `check` enforces it
//! on build and `Catalog.load` on reading.
const std = @import("std");
const Writer = std.Io.Writer;

pub const format = @import("i18n/format.zig");
pub const Locale = @import("i18n/locale.zig").Locale;
const logger = @import("logger.zig");
const Money = @import("money.zig").Money;

/// Scope of the log lines of this file.
const module_name: []const u8 = "commons.i18n";
/// What fills a placeholder. `plain` is a number without separator of thousands, `code` also with two digits at
/// least; `amount` is money without symbol.
pub const Value = union(enum) {
    text: []const u8,
    number: i64,
    plain: u32,
    code: u32,
    amount: u64,
    money: Money,
    date: format.Date,
    year_month: format.Date,

    fn write(self: Value, w: *Writer, file: []const u8) Writer.Error!void {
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
};

/// What fills the placeholder `{name}` of a message.
pub const Arg = struct { name: []const u8, value: Value };

/// Refuses to compile files that differ. Only the compiler reads them: nothing of them goes into the binary.
pub fn check(comptime pt_br: []const u8, comptime en_us: []const u8) void {
    comptime {
        @setEvalBranchQuota(200_000_000);
        if (unbuildable(pt_br, en_us)) |key| @compileError("i18n: pt-BR and en-US differ, or lack, at key " ++ key);
    }
}

/// A key and its message, both slices of the file.
pub const Pair = struct { []const u8, []const u8 };

/// The `key=value` pairs of `file`, in the order of the keys (the repeated ones side by side), at compile time.
pub fn pairs(comptime file: []const u8) []const Pair {
    comptime {
        @setEvalBranchQuota(200_000_000);
        var total: usize = 0;
        var counting: Entries = .init(file);
        while (counting.next()) |_| total += 1;
        var out: [total]Pair = undefined;
        var entries: Entries = .init(file);
        var at: usize = 0;
        while (entries.next()) |entry| : (at += 1) out[at] = .{ entry.key, entry.value };
        std.mem.sortUnstable(Pair, &out, {}, before);
        const sorted = out;
        return &sorted;
    }
}

fn before(_: void, a: Pair, b: Pair) bool {
    return std.mem.lessThan(u8, a[0], b[0]);
}

/// What `invalid` finds, walking the keys in order: `invalid` allocates its indexes, which the compiler cannot.
fn unbuildable(comptime first: []const u8, comptime second: []const u8) ?[]const u8 {
    comptime {
        const a = pairs(first);
        const b = pairs(second);
        for (0..@max(a.len, b.len)) |at| {
            if (at == a.len) return b[at][0];
            if (at == b.len) return a[at][0];
            if (!std.mem.eql(u8, a[at][0], b[at][0])) return if (before({}, a[at], b[at])) a[at][0] else b[at][0];
            if (at != 0 and std.mem.eql(u8, a[at][0], a[at - 1][0])) return a[at][0];
            if (std.mem.startsWith(u8, a[at][0], "format.")) continue;
            if (!holds(a[at][1], b[at][1]) or !holds(b[at][1], a[at][1])) return a[at][0];
        }
        return lacks(first);
    }
}

/// The messages, read at run time from `pt_BR.properties` and `en_US.properties` of a directory.
pub const Catalog = struct {
    pt_br: []const u8,
    en_us: []const u8,

    const limit: std.Io.Limit = .limited(1 << 20);

    /// `error.Mismatch` when the files differ, so that an edited file can't leave a message out.
    pub fn load(a: std.mem.Allocator, io: std.Io, dir: std.Io.Dir) !Catalog {
        logger.trace(module_name, "catalog loading", .{});
        const pt_br = try dir.readFileAlloc(io, "pt_BR.properties", a, limit);
        errdefer a.free(pt_br);
        const en_us = try dir.readFileAlloc(io, "en_US.properties", a, limit);
        errdefer a.free(en_us);
        if (try invalid(a, pt_br, en_us)) |key| {
            logger.warn(module_name, "catalog files differ, or lack, at key {s}", .{key});
            return error.Mismatch;
        }
        return .{ .pt_br = pt_br, .en_us = en_us };
    }

    pub fn deinit(self: Catalog, a: std.mem.Allocator) void {
        logger.trace(module_name, "catalog closing", .{});
        a.free(self.pt_br);
        a.free(self.en_us);
    }

    /// The message file of `locale`, which the functions of `format` read.
    pub fn file(self: Catalog, locale: Locale) []const u8 {
        return switch (locale) {
            .pt_BR => self.pt_br,
            .en_US => self.en_us,
        };
    }

    /// The template of `key`; a key without message is its own.
    pub fn template(self: Catalog, locale: Locale, key: []const u8) []const u8 {
        return term(self.file(locale), key);
    }

    /// The message of `key` with its placeholders filled.
    pub fn write(self: Catalog, w: *Writer, locale: Locale, key: []const u8, args: []const Arg) Writer.Error!void {
        try fill(w, self.file(locale), self.template(locale, key), args);
    }
};

/// `template` with each `{name}` replaced by its argument; one without argument stays as written.
pub fn fill(w: *Writer, file: []const u8, template: []const u8, args: []const Arg) Writer.Error!void {
    var rest = template;
    while (std.mem.indexOfScalar(u8, rest, '{')) |open| {
        const close = std.mem.indexOfScalarPos(u8, rest, open, '}') orelse break;
        try w.writeAll(rest[0..open]);
        if (argument(args, rest[open + 1 .. close])) |value| try value.write(w, file) else try w.writeAll(rest[open .. close + 1]);
        rest = rest[close + 1 ..];
    }
    try w.writeAll(rest);
}

/// The text of `key` in `file`; a key without one is its own.
pub fn term(file: []const u8, key: []const u8) []const u8 {
    return lookup(file, key) orelse key;
}

/// The first key that makes the two files unusable: see `mismatch` and `lacks`. `a` is only used during the call.
pub fn invalid(a: std.mem.Allocator, first: []const u8, second: []const u8) !?[]const u8 {
    return try mismatch(a, first, second) orelse lacks(first);
}

/// The first key of `format.keys` that `file` doesn't have.
pub fn lacks(file: []const u8) ?[]const u8 {
    for (format.keys) |key| {
        if (lookup(file, key) == null) return key;
    }
    return null;
}

/// The first key that one file has and the other doesn't, that repeats, or whose placeholders differ; those of the
/// `format.*` keys may differ, each language ordering a date its way. `a` is only used during the call.
pub fn mismatch(a: std.mem.Allocator, first: []const u8, second: []const u8) !?[]const u8 {
    var of_first = try index(a, first);
    defer of_first.deinit(a);
    var of_second = try index(a, second);
    defer of_second.deinit(a);
    return uncovered(of_first, of_second) orelse uncovered(of_second, of_first);
}

/// The messages of a file by key, in its order.
const Index = std.array_hash_map.String(Message);
/// `value` is the one of the first line with the key; `repeated`, whether another line has it too.
const Message = struct { value: []const u8, repeated: bool = false };

/// One pass over `file`: searching it for each key takes seconds in debug with a thousand of them.
fn index(a: std.mem.Allocator, file: []const u8) !Index {
    var found: Index = .empty;
    errdefer found.deinit(a);
    var entries: Entries = .init(file);
    while (entries.next()) |entry| {
        const slot = try found.getOrPut(a, entry.key);
        if (slot.found_existing) slot.value_ptr.repeated = true else slot.value_ptr.* = .{ .value = entry.value };
    }
    return found;
}

fn uncovered(of: Index, by: Index) ?[]const u8 {
    for (of.keys(), of.values()) |key, message| {
        if (message.repeated) return key;
        const other = by.get(key) orelse return key;
        if (!std.mem.startsWith(u8, key, "format.") and !holds(other.value, message.value)) return key;
    }
    return null;
}

/// Whether `template` has every placeholder of `of`.
fn holds(template: []const u8, of: []const u8) bool {
    var rest = of;
    while (std.mem.indexOfScalar(u8, rest, '{')) |open| {
        const close = std.mem.indexOfScalarPos(u8, rest, open, '}') orelse break;
        if (std.mem.indexOf(u8, template, rest[open .. close + 1]) == null) return false;
        rest = rest[close + 1 ..];
    }
    return true;
}

fn argument(args: []const Arg, name: []const u8) ?Value {
    for (args) |arg| {
        if (std.mem.eql(u8, arg.name, name)) return arg.value;
    }
    return null;
}

fn lookup(file: []const u8, key: []const u8) ?[]const u8 {
    var entries: Entries = .init(file);
    while (entries.next()) |entry| {
        if (std.mem.eql(u8, entry.key, key)) return entry.value;
    }
    return null;
}

/// The `key=value` lines of a file; blank ones and those starting with `#` are comments.
const Entries = struct {
    lines: std.mem.SplitIterator(u8, .scalar),

    /// One line, both sides slices of the file.
    const Entry = struct { key: []const u8, value: []const u8 };

    fn init(file: []const u8) Entries {
        return .{ .lines = std.mem.splitScalar(u8, file, '\n') };
    }

    fn next(self: *Entries) ?Entry {
        while (self.lines.next()) |line| {
            const text = std.mem.trim(u8, line, " \t\r");
            if (std.mem.startsWith(u8, text, "#")) continue;
            const at = std.mem.indexOfScalar(u8, text, '=') orelse continue;
            return .{ .key = text[0..at], .value = text[at + 1 ..] };
        }
        return null;
    }
};
