//! The facade of the Configuração screen that answers by calling the use case, with no HTTP.
const use_cases = @import("application/usecases/preferences_use_case.zig");
const facades = @import("infrastructure/ui/screens/facade/settings_facade.zig");

/// The use case behind the port; it must outlive the facade it gives, which points to it.
pub const LocalSettingsFacade = struct {
    use_case: use_cases.PreferencesUseCase,

    /// Valid while `self` is.
    pub fn facade(self: *LocalSettingsFacade) facades.SettingsFacade {
        return .{ .context = self, .get_fn = get, .set_fn = set };
    }

    fn get(context: *anyopaque, name: []const u8) facades.Outcome {
        const self: *LocalSettingsFacade = @ptrCast(@alignCast(context));
        return self.use_case.get(name);
    }

    fn set(context: *anyopaque, name: []const u8, value: []const u8) anyerror!facades.Outcome {
        const self: *LocalSettingsFacade = @ptrCast(@alignCast(context));
        return self.use_case.set(name, value);
    }
};
