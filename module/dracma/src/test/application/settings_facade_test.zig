const std = @import("std");
const equal = std.testing.expectEqual;
const equalText = std.testing.expectEqualStrings;

const domain = @import("domain/preferences/settings.zig");
const locals = @import("infrastructure/ui/screens/facade/local/local_settings_facade.zig");
const stores = @import("application/ports/settings_store.zig");

const Memory = struct {
    saved: u32 = 0,
    toast: u8 = 0,
    fail: bool = false,

    fn store(self: *Memory) stores.SettingsStore {
        return .{ .context = self, .save_fn = save };
    }

    fn save(context: *anyopaque, settings: *const domain.Settings) anyerror!void {
        const self: *Memory = @ptrCast(@alignCast(context));
        if (self.fail) return error.DiskFull;
        self.saved += 1;
        self.toast = settings.of(.DURATION_TOAST);
    }
};

test "reads the default and keeps what the rule accepts" {
    var memory: Memory = .{};
    var local: locals.LocalSettingsFacade = .{ .use_case = .{ .store = memory.store() } };
    const screen = local.facade();

    try equal(@as(u8, 3), screen.get("DURATION_TOAST").done);
    try equal(@as(u8, 10), (try screen.set("DURATION_TOAST", "10")).done);
    try equal(@as(u8, 10), screen.get("DURATION_TOAST").done);
    try equal(@as(u32, 1), memory.saved);
    try equal(@as(u8, 10), memory.toast);
}

test "a refusal changes and keeps nothing" {
    var memory: Memory = .{};
    var local: locals.LocalSettingsFacade = .{ .use_case = .{ .store = memory.store() } };
    const screen = local.facade();

    try equalText("settings.DURATION_TOAST.range", (try screen.set("DURATION_TOAST", "61")).refused.key);
    try equalText("settings.not_found", screen.get("NOPE").refused.key);
    try equal(@as(u8, 3), screen.get("DURATION_TOAST").done);
    try equal(@as(u32, 0), memory.saved);
}

test "a store that fails fails the change" {
    var memory: Memory = .{ .fail = true };
    var local: locals.LocalSettingsFacade = .{ .use_case = .{ .store = memory.store() } };

    try std.testing.expectError(error.DiskFull, local.facade().set("DURATION_TOAST", "10"));
}
