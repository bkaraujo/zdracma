//! Driving port of the Configuração screen: everything the screen asks, in one place. The screen only knows this type;
//! behind it are the local implementation (`standalone`, `server`) or one that speaks HTTP (`client`).
const refusals = @import("domain/shared/refusal.zig");

pub const Outcome = refusals.Outcome(u8);

pub const GetFn = *const fn (context: *anyopaque, name: []const u8) Outcome;
pub const SetFn = *const fn (context: *anyopaque, name: []const u8, value: []const u8) anyerror!Outcome;

pub const SettingsFacade = struct {
    context: *anyopaque,
    get_fn: GetFn,
    set_fn: SetFn,

    /// The value in use of the setting.
    pub fn get(self: SettingsFacade, name: []const u8) Outcome {
        return self.get_fn(self.context, name);
    }

    /// Changes the setting and keeps it; a refusal changes nothing.
    pub fn set(self: SettingsFacade, name: []const u8, value: []const u8) !Outcome {
        return self.set_fn(self.context, name, value);
    }
};
