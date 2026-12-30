//! Money in cents, written the Brazilian way (`1.234,56`). The field types like a calculator: each digit enters on the
//! right (1, 2, 3 is 1,23), Backspace takes the last digit off, `-` flips the sign and `+` drops it; Control+C copies
//! the amount and Control+V reads one (`R$ -1.234,56`, `1234,5`, `12`).
const std = @import("std");

const inputs = @import("infrastructure/ui/toolkit/input.zig");
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;

/// Twelve digits: up to R$ 9.999.999.999,99.
pub const limit: i64 = 999_999_999_999;

/// How the field is laid out and which amounts it takes.
pub const Options = struct {
    width: uis.Size = .{ .grow = 1 },
    /// Whether `-` is taken.
    signed: bool = true,
};

/// What happened to the field on this frame: its amount changed, Enter was pressed, and whether it has the keyboard.
pub const Result = struct { changed: bool = false, submitted: bool = false, focused: bool = false };

/// Room for the longest amount: sign, 15 digits and dots, comma and cents.
pub const Buffer = [32]u8;

/// `cents` as `-1.234,56`.
pub fn format(buffer: *Buffer, cents: i64) []const u8 {
    const magnitude: u64 = @abs(cents);
    var reversed: [20]u8 = undefined;
    var count: usize = 0;
    var rest = magnitude / 100;
    while (true) {
        reversed[count] = '0' + @as(u8, @intCast(rest % 10));
        count += 1;
        rest /= 10;
        if (rest == 0) break;
    }
    var length: usize = 0;
    if (cents < 0) length = put(buffer, length, '-');
    var index = count;
    while (index > 0) {
        index -= 1;
        if (index % 3 == 2 and index + 1 < count) length = put(buffer, length, '.');
        length = put(buffer, length, reversed[index]);
    }
    length = put(buffer, length, ',');
    length = put(buffer, length, '0' + @as(u8, @intCast(magnitude % 100 / 10)));
    length = put(buffer, length, '0' + @as(u8, @intCast(magnitude % 10)));
    return buffer[0..length];
}

fn put(buffer: *Buffer, length: usize, char: u8) usize {
    buffer[length] = char;
    return length + 1;
}

/// An amount being read: reais, then cents after the comma.
const Reading = struct {
    whole: i64 = 0,
    cents: i64 = 0,
    /// Digits after the comma, once there is one.
    places: ?u8 = null,
    digits: usize = 0,
    negative: bool = false,

    /// False when `char` cannot be part of an amount.
    fn step(self: *Reading, char: u8) bool {
        switch (char) {
            '0'...'9' => return self.digit(char - '0'),
            ',' => {
                if (self.places != null) return false;
                self.places = 0;
            },
            '-' => self.negative = true,
            '.', ' ', 'R', '$' => {},
            else => return false,
        }
        return true;
    }

    fn digit(self: *Reading, value: u8) bool {
        self.digits += 1;
        const count = self.places orelse {
            self.whole = self.whole *| 10 +| value;
            return true;
        };
        if (count == 2) return false;
        self.cents = self.cents * 10 + value;
        self.places = count + 1;
        return true;
    }
};

/// Where the cents start in an amount written with dots alone (`1234.56`): at the only one, when what follows it is no
/// group of thousands (`1.234`).
fn point(text: []const u8) ?usize {
    const written = std.mem.trimEnd(u8, text, " ");
    const at = std.mem.indexOfScalar(u8, written, '.') orelse return null;
    if (std.mem.indexOfScalar(u8, written, ',') != null or std.mem.lastIndexOfScalar(u8, written, '.') != at) return null;
    const places = written.len - at - 1;
    return if (places == 1 or places == 2) at else null;
}

/// An amount written by a person: `R$`, spaces and dots are skipped, a comma starts the cents, and so does the only dot
/// of `1234.56`. Null when there are no digits, more than two cents digits, a second comma, any other character, or more
/// than `limit`.
pub fn parse(text: []const u8) ?i64 {
    var reading: Reading = .{};
    const cents_at = point(text);
    for (text, 0..) |char, at| if (!reading.step(if (at == cents_at) ',' else char)) return null;
    if (reading.digits == 0) return null;
    const cents = if (reading.places == @as(?u8, 1)) reading.cents * 10 else reading.cents;
    const total = reading.whole *| 100 +| cents;
    if (total > limit) return null;
    return if (reading.negative) -total else total;
}

pub fn money(ui: *Ui, theme: *const themes.Theme, key: uis.Key, cents: *i64, options: Options) !Result {
    const padding = ui.px(theme.space.medium);
    const height: uis.Size = .{ .fixed = ui.px(theme.row) };
    const inset: uis.Insets = .symmetric(padding, 0);
    _ = try ui.open(key, .{ .axis = .row, .width = options.width, .height = height, .padding = inset, .cross = .center, .justify = .end });
    const state = try ui.interact(.{ .focusable = true });
    var result: Result = .{ .focused = state.focused };
    if (state.focused) try edit(ui, cents, options, &result);
    try ui.paint(.{ .fill = .{ .color = theme.palette.surface, .radius = theme.radius } });

    const buttons = @import("infrastructure/ui/widgets/button.zig");
    try buttons.outline(ui, theme, state.focused, theme.radius);
    ui.clip();
    var buffer: Buffer = undefined;
    const text = format(&buffer, cents.*);

    const messages = @import("domain/shared/messages.zig");
    const shown = try std.fmt.allocPrint(ui.scratch, messages.text("format.currency.symbol") ++ " {s}", .{text});
    const style = themes.style(themes.regular, theme.sizes.body, ui.scale);
    const size = try ui.measure(shown, style);
    _ = try ui.leaf(.{ .name = "text" }, .{ .content = .{ size[0] +| ui.px(2), size[1] } });
    const color = if (cents.* < 0) theme.palette.negative else theme.palette.text;
    try ui.paint(.{ .text = .{ .text = shown, .style = style, .color = color } });
    if (state.focused) try ui.paint(.{ .bar = .{ .x = size[0] +| ui.px(1), .width = @max(ui.px(1), 1), .color = theme.palette.text } });
    try ui.close();
    return result;
}

/// The keys and text of the frame on `cents`, as the field takes them; Enter submits.
pub fn edit(ui: *Ui, cents: *i64, options: Options, result: *Result) !void {
    const input = &ui.input;
    var index: usize = 0;
    while (index < input.keys.items.len) {
        if (try apply(ui, cents, input.keys.items[index], result)) _ = input.keys.orderedRemove(index) else index += 1;
    }
    for (input.text.items) |char| result.changed = typed(cents, char, options) or result.changed;
    input.text.clearRetainingCapacity();
    if (input.takePaste(ui.focus)) |text| result.changed = pasted(cents, text, options) or result.changed;
    if (result.changed) ui.input.edited();
}

/// Pasted text replaces the amount when it reads as one.
fn pasted(cents: *i64, text: []const u8, options: Options) bool {
    const value = parse(text) orelse return false;
    return set(cents, if (options.signed) value else @as(i64, @intCast(@abs(value))));
}

fn apply(ui: *Ui, cents: *i64, press: inputs.KeyPress, result: *Result) !bool {
    switch (press.key) {
        .backspace => result.changed = set(cents, @divTrunc(cents.*, 10)) or result.changed,
        .delete => result.changed = set(cents, 0) or result.changed,
        .enter => result.submitted = true,
        .character => return shortcut(ui, cents, press),
        else => return false,
    }
    return true;
}

fn shortcut(ui: *Ui, cents: *i64, press: inputs.KeyPress) !bool {
    if (!press.modifiers.control) return false;
    switch (press.codepoint) {
        'c' => {
            var buffer: Buffer = undefined;
            try ui.copy(format(&buffer, cents.*));
        },
        'v' => ui.paste(),
        else => return false,
    }
    return true;
}

/// A typed character: a digit enters on the right while it fits; signs flip or drop.
fn typed(cents: *i64, char: u8, options: Options) bool {
    return switch (char) {
        '0'...'9' => {
            const magnitude: i64 = @intCast(@abs(cents.*));
            const grown = magnitude * 10 + (char - '0');
            if (grown > limit) return false;
            return set(cents, if (cents.* < 0) -grown else grown);
        },
        '-' => options.signed and set(cents, -cents.*),
        '+' => set(cents, @intCast(@abs(cents.*))),
        else => false,
    };
}

fn set(cents: *i64, value: i64) bool {
    defer cents.* = value;
    return value != cents.*;
}
