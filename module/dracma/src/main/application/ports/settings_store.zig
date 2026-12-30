//! Driven port: where the settings of the device are kept. The adapter (a file, memory) is given by whoever builds the application.
const domain = @import("domain/preferences/settings.zig");

/// Keeps the whole of `settings`, only borrowed during the call; `context` is the adapter's.
pub const SaveFn = *const fn (context: *anyopaque, settings: *const domain.Settings) anyerror!void;

/// The store as its adapter gives it. It only writes: the settings in use are in the use case.
pub const SettingsStore = struct {
    context: *anyopaque,
    save_fn: SaveFn,

    pub fn save(self: SettingsStore, settings: *const domain.Settings) !void {
        return self.save_fn(self.context, settings);
    }
};
