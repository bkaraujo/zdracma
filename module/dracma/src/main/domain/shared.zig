//! What every context of the domain shares: `date`, `id`, `money`, `limit` (a business limit), `refusal` (why something was
//! refused, as a value) and `messages` (the visible text, by key).
//!
//! The public API of `shared`: the files of `shared/` are private, and the build refuses them to the rest of the code (`layer`).
pub const date = @import("domain/shared/date.zig");
pub const id = @import("domain/shared/id.zig");
pub const limit = @import("domain/shared/limit.zig");
pub const messages = @import("domain/shared/messages.zig");
pub const money = @import("domain/shared/money.zig");
pub const refusal = @import("domain/shared/refusal.zig");
