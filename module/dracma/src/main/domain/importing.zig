//! The rules of importing statements and invoices; reading the files is of `infrastructure/importing/`. One namespace per
//! subject: `document`, `review`, `rule`, `history` and `confirm`.
//!
//! The public API of `importing`: the files of `importing/` are private, and the build refuses them to the rest of the
//! code (`layer`).
pub const confirm = @import("domain/importing/confirm.zig");
pub const document = @import("domain/importing/document.zig");
pub const history = @import("domain/importing/history.zig");
pub const review = @import("domain/importing/review.zig");
pub const rule = @import("domain/importing/rule.zig");
