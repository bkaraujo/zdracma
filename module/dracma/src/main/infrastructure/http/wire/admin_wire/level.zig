//! The methods of `Level`.
const health = @import("application/admin.zig").health;
const types = @import("infrastructure/http/wire/admin_wire/types.zig");
const Level = types.Level;

pub fn of(given: health.Level) Level {
    return switch (given) {
        .normal => .normal,
        .attention => .attention,
        .problem => .problem,
    };
}

pub fn level(self: Level) health.Level {
    return switch (self) {
        .normal => .normal,
        .attention => .attention,
        .problem => .problem,
    };
}
