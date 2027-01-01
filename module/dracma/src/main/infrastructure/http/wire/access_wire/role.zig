//! The methods of `Role`.
const access = @import("application/access.zig");
const types = @import("infrastructure/http/wire/access_wire/types.zig");
const Role = types.Role;

pub fn of(given: access.Role) Role {
    return switch (given) {
        .owner => .owner,
        .editor => .editor,
        .reader => .reader,
    };
}

/// Null for `none`.
pub fn role(self: Role) ?access.Role {
    return switch (self) {
        .none => null,
        .owner => .owner,
        .editor => .editor,
        .reader => .reader,
    };
}
