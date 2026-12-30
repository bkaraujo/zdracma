//! The dead keys and the Compose sequences (`~` then `a` types `ã`), from the Compose files of X: a line
//! `<dead_tilde> <a> : "ã" atilde` per sequence, `include "<path>"` with `%L` (the file of the locale), `%H` (the home)
//! and `%S` (the system's directory). The table is the files read, sorted by sequence; the state follows the keys
//! typed, as libxkbcommon's `xkb_compose_state`: a modifier is let through, a key that starts or goes on with a
//! sequence types nothing yet, the last one types the sequence's text, and one that fits none cancels it.
const std = @import("std");
const Allocator = std.mem.Allocator;

const xcursor = @import("infrastructure/ui/platform/linux/xcursor.zig");
const keysym = @import("infrastructure/ui/platform/xkb/keysym.zig");

/// The keys of a sequence at most: longer ones are not read.
pub const max_keys = 8;
/// `include`s inside `include`s at most.
const max_depth = 8;

/// The keysyms to type, in order, and the UTF-8 they give; both in the arena of the table.
const Sequence = struct { keys: []const u32, text: []const u8 };

/// Where the files are: the system's directory (`/usr/share/X11/locale`), the home, and the locale's file (its path
/// from the system's directory, as `compose.dir` says), for `%S`, `%H` and `%L`.
pub const Places = struct { system: []const u8, home: ?[]const u8 = null, locale: ?[]const u8 = null };

/// The sequences, sorted by their keys (`lowerBound` needs it); none is the beginning of another.
pub const Table = struct {
    sequences: []const Sequence = &.{},

    /// The table of the file `path` and of the ones it includes; one that cannot be read adds nothing.
    pub fn load(arena: Allocator, reader: xcursor.Reader, places: Places, path: []const u8) Allocator.Error!Table {
        var list: std.ArrayList(Sequence) = .empty;
        try readFile(arena, .{ .reader = reader, .places = places, .list = &list }, path, 0);
        std.mem.sort(Sequence, list.items, {}, before);
        // Of the same sequence written twice, the last one stays; one that begins a longer one gives way to it, as
        // libxkbcommon does (it sorts right before it).
        var kept: std.ArrayList(Sequence) = .empty;
        for (list.items, 0..) |sequence, index| {
            const next = index + 1;
            if (next < list.items.len and std.mem.startsWith(u32, list.items[next].keys, sequence.keys)) continue;
            try kept.append(arena, sequence);
        }
        return .{ .sequences = kept.items };
    }

    /// The first sequence not before `keys`.
    fn lowerBound(self: Table, keys: []const u32) usize {
        var low: usize = 0;
        var high = self.sequences.len;
        while (low < high) {
            const middle = low + (high - low) / 2;
            if (order(self.sequences[middle].keys, keys) == .lt) low = middle + 1 else high = middle;
        }
        return low;
    }
};

fn order(a: []const u32, b: []const u32) std.math.Order {
    return std.mem.order(u32, a, b);
}

fn before(_: void, a: Sequence, b: Sequence) bool {
    return order(a.keys, b.keys) == .lt;
}

/// What a key pressed did to the sequence being typed.
pub const Status = union(enum) {
    /// The key is not part of a sequence (or is a modifier): it types as it is.
    nothing,
    /// The key starts or goes on with a sequence: it types nothing yet.
    composing,
    /// The last key of a sequence: it types this.
    composed: []const u8,
    /// The key fits no sequence of the ones begun: they are dropped, and the key types as it is.
    cancelled,
};

/// The sequence being typed: its first `len` keys are in `keys`.
pub const State = struct {
    table: Table,
    keys: [max_keys]u32 = undefined,
    len: usize = 0,

    /// A sequence has at most `max_keys`, so one begun has fewer: there is room for the next key.
    pub fn feed(self: *State, sym: u32) Status {
        if (keysym.isModifier(sym) or sym == keysym.no_symbol) return .nothing;
        const begun = self.len > 0;
        self.keys[self.len] = sym;
        const keys = self.keys[0 .. self.len + 1];
        const at = self.table.lowerBound(keys);
        if (at == self.table.sequences.len or !std.mem.startsWith(u32, self.table.sequences[at].keys, keys)) {
            self.len = 0;
            return if (begun) .cancelled else .nothing;
        }
        const found = self.table.sequences[at];
        if (found.keys.len == keys.len) {
            self.len = 0;
            return .{ .composed = found.text };
        }
        self.len += 1;
        return .composing;
    }
};

/// What reading a file and the ones it includes shares: `list` gets the sequences as they come, not sorted.
const Reading = struct { reader: xcursor.Reader, places: Places, list: *std.ArrayList(Sequence) };

fn readFile(arena: Allocator, reading: Reading, path: []const u8, depth: usize) Allocator.Error!void {
    if (depth >= max_depth) return;
    const text = reading.reader.readFn(reading.reader.context, arena, path) orelse return;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t\r");
        if (std.mem.startsWith(u8, line, "include")) {
            const path_of = try quoted(arena, line["include".len..]) orelse continue;
            const included = try expand(arena, reading.places, path_of) orelse continue;
            try readFile(arena, reading, included, depth + 1);
            continue;
        }
        if (try sequenceOf(arena, line)) |sequence| try reading.list.append(arena, sequence);
    }
}

/// `%L`, `%H` and `%S` of an `include`, and `%%`; null when the place is not known.
fn expand(arena: Allocator, places: Places, path: []const u8) Allocator.Error!?[]const u8 {
    var result: std.ArrayList(u8) = .empty;
    var at: usize = 0;
    while (at < path.len) : (at += 1) {
        if (path[at] != '%' or at + 1 == path.len) {
            try result.append(arena, path[at]);
            continue;
        }
        at += 1;
        switch (path[at]) {
            'L' => try result.print(arena, "{s}/{s}", .{ places.system, places.locale orelse return null }),
            'H' => try result.appendSlice(arena, places.home orelse return null),
            'S' => try result.appendSlice(arena, places.system),
            else => try result.append(arena, path[at]),
        }
    }
    return result.items;
}

/// `<dead_tilde> <a> : "ã" atilde`; null for a line that is not a sequence (a comment), or has a key not known or a
/// modifier before a key (`!Ctrl <a>`, not read).
fn sequenceOf(arena: Allocator, line: []const u8) Allocator.Error!?Sequence {
    var keys: std.ArrayList(u32) = .empty;
    var at: usize = 0;
    while (true) {
        while (at < line.len and (line[at] == ' ' or line[at] == '\t')) at += 1;
        if (at == line.len or line[at] != '<') break;
        const end = std.mem.indexOfScalarPos(u8, line, at, '>') orelse return null;
        try keys.append(arena, keysym.fromName(line[at + 1 .. end]) orelse return null);
        at = end + 1;
    }
    if (keys.items.len == 0 or keys.items.len > max_keys or at == line.len or line[at] != ':') return null;
    const text = try quoted(arena, line[at + 1 ..]) orelse return null;
    if (text.len == 0) return null;
    return .{ .keys = keys.items, .text = text };
}

/// The string after the spaces of `rest`, with its escapes (`\"`, `\\`, `\n`, octal `\123` and hex `\x41`); null when
/// there is none or it does not close.
fn quoted(arena: Allocator, rest: []const u8) Allocator.Error!?[]const u8 {
    const trimmed = std.mem.trimStart(u8, rest, " \t");
    if (trimmed.len == 0 or trimmed[0] != '"') return null;
    var result: std.ArrayList(u8) = .empty;
    var at: usize = 1;
    while (at < trimmed.len) {
        const c = trimmed[at];
        at += 1;
        if (c == '"') return result.items;
        const byte = if (c == '\\' and at < trimmed.len) escape(trimmed, &at) else c;
        try result.append(arena, byte);
    }
    return null;
}

fn escape(text: []const u8, at: *usize) u8 {
    const c = text[at.*];
    at.* += 1;
    switch (c) {
        'n' => return '\n',
        'x', 'X' => return digits(text, at, 16, 2),
        '0'...'7' => {
            at.* -= 1;
            return digits(text, at, 8, 3);
        },
        else => return c,
    }
}

/// Up to `most` digits of `base` from `at`.
fn digits(text: []const u8, at: *usize, base: u8, most: usize) u8 {
    var value: u32 = 0;
    var count: usize = 0;
    while (count < most and at.* < text.len) : (count += 1) {
        const digit = std.fmt.charToDigit(text[at.*], base) catch break;
        value = value * base + digit;
        at.* += 1;
    }
    return @truncate(value);
}

/// The file of `locale` in the system's `compose.dir` (lines `<file>: <locale>`); null when it lists none.
pub fn localeFile(dir: []const u8, locale: []const u8) ?[]const u8 {
    var lines = std.mem.splitScalar(u8, dir, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t\r");
        if (line.len == 0 or line[0] == '#') continue;
        const colon = std.mem.indexOfScalar(u8, line, ':') orelse continue;
        if (std.mem.eql(u8, std.mem.trim(u8, line[colon + 1 ..], " \t"), locale)) return line[0..colon];
    }
    return null;
}
