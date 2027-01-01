//! The functions of `access/use_case`.
const types = @import("application/access/use_case/types.zig");
const Keys = types.Keys;
const refusals = @import("domain/shared.zig").refusal;
const Refusal = refusals.Refusal;

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.application.access.use_case";

/// What the directory answered: nothing, and then the log says what was `done`; a refusal, or the error of the storage.
pub fn settled(answer: anyerror!void, keys: Keys, comptime done: []const u8) !?Refusal {
    answer catch |err| return refusal(err, keys);

    const logger = @import("commons/logger.zig");
    logger.info(module_name, done, .{});
    return null;
}

pub fn refusal(err: anyerror, keys: Keys) !?Refusal {
    return switch (err) {
        error.NotFound => Refusal.notFound(keys.not_found),
        error.AlreadyExists => Refusal.rule(keys.exists),
        error.Denied => Refusal.rule("access.denied"),
        error.BadCode => Refusal.rule("access.code.invalid"),
        else => err,
    };
}
