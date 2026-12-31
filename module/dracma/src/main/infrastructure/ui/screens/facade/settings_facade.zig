//! Driving port of the Configuração screen: everything the screen asks, in one place. The screen only knows this type;
//! behind it are the local implementation (`standalone`, `server`) or one that speaks HTTP (`client`).
const refusals = @import("domain/shared.zig").refusal;

/// The value of the setting, or why it was refused.
pub const Outcome = refusals.Outcome(u8);

/// What an implementation gives for `get`; `context` is the one of the facade.
pub const GetFn = *const fn (context: *anyopaque, name: []const u8) Outcome;
/// What an implementation gives for `set`; an error is a failure to keep it, not a refusal.
pub const SetFn = *const fn (context: *anyopaque, name: []const u8, value: []const u8) anyerror!Outcome;

/// The port: who implements it keeps `context` alive while the screen uses it.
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
