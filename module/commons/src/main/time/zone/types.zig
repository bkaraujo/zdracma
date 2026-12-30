//! The types of `time/zone`. The functions are in the other files of the directory; a type names the ones that are its
//! methods.
const std = @import("std");

const rules = @import("time/zone/rule.zig");
const parsing = @import("time/zone/rule_parser.zig");
const zones = @import("time/zone/zone.zig");

/// The text is not a rule of `TZ`.
pub const Error = error{Invalid};

/// Where the zone comes from: `TZ` and `TZDIR` of the environment, and the file of the system.
pub const Settings = struct {
    name: ?[]const u8 = null,
    folder: ?[]const u8 = null,
    local: []const u8 = "/etc/localtime",
};

/// The changes of the clock known so far and the rule for the ones to come; with neither, UTC.
pub const Zone = struct {
    table: ?std.Tz = null,
    /// After the last change of the table, or alone.
    rule: ?Rule = null,

    pub const utc: Zone = .{};

    pub const offset = zones.offset;
};

/// The offset all year, or two of them, each from its change on.
pub const Rule = struct {
    standard: i32,
    summer: ?Summer = null,

    pub const offset = rules.offset;
};

/// The summer time: its offset from UTC, in seconds, and the changes into it and out of it.
pub const Summer = struct { offset: i32, start: Change, end: Change };

/// A day of every year and the time of it, in seconds, by the clock before the change.
pub const Change = struct {
    day: Day,
    seconds: i32,

    pub const at = rules.at;
};

/// The three ways POSIX names a day of the year.
pub const Day = union(enum) {
    /// A day of the week (0 is Sunday) of the week 1 to 4 of a month; 5 is the last one.
    month: struct { month: u8, week: u8, weekday: u8 },
    /// 1 to 365, never counting February 29.
    julian: u16,
    /// 0 to 365, counting it.
    ordinal: u16,

    pub const of = rules.of;
};

/// Reads the pieces of a rule of `TZ`, from left to right.
pub const RuleParser = struct {
    text: []const u8,
    at: usize = 0,

    pub const done = parsing.done;
    pub const peek = parsing.peek;
};
