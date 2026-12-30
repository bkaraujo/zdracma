//! The type of `logger/core`, with its constants. The functions are in the other files of the directory; the type names the
//! ones that are its methods.
const std = @import("std");

const Lock = @import("concurrency.zig").Lock;
const console = @import("logger/channel/console.zig").console;
const Channel = @import("logger/channel/types.zig").Channel;
const cores = @import("logger/core/core.zig");
const LogFilter = @import("logger/filter/types.zig").LogFilter;

/// Bytes of the buffer a message is formatted in, its closing NUL included: what does not fit is cut.
pub const message_capacity = 2048;
/// Bytes of a whole line: the message, and room for the time, the color, the level and the scope.
pub const line_capacity = message_capacity + 512;
/// Bytes of `YYYY-MM-DD HH:MM:SS.uuuuuu`.
pub const timestamp_length = 26;
/// The most channels at once, the console one included: they are kept in the `Core`, with no allocation.
pub const max_channels = 8;

/// The logger behind `logger.zig`: the level filter and the channels, with their locks; the functions may be called from any
/// thread.
pub const Core = struct {
    /// Of the filter and the list of channels: held for an instant, by every message, even one that is not emitted.
    mutex: Lock = .{},
    /// Of the lines on their way to the channels, which may be slow (a disk); taken before `mutex` by who takes both.
    delivery: Lock = .{},
    filter: LogFilter = LogFilter.init(std.mem.Allocator.failing, .info),
    channels: [max_channels]Channel = @splat(console),
    count: usize = 1,

    pub const init = cores.init;
    pub const useEnvironment = cores.useEnvironment;
    pub const applyVariable = cores.applyVariable;
    pub const deinit = cores.deinit;
    pub const level = cores.level;
    pub const setLevel = cores.setLevel;
    pub const scopeLevel = cores.scopeLevel;
    pub const setScopeLevel = cores.setScopeLevel;
    pub const removeScopeLevel = cores.removeScopeLevel;
    pub const clearScopeLevels = cores.clearScopeLevels;
    pub const enabled = cores.enabled;
    pub const addChannel = cores.addChannel;
    pub const setChannel = cores.setChannel;
    pub const removeChannel = cores.removeChannel;
    pub const emit = cores.emit;
};

/// `struct tm` of C on 64-bit Linux and macOS.
pub const Tm = extern struct {
    sec: c_int,
    min: c_int,
    hour: c_int,
    mday: c_int,
    mon: c_int,
    year: c_int,
    wday: c_int,
    yday: c_int,
    isdst: c_int,
    gmtoff: c_long,
    zone: ?[*:0]const u8,
};
