//! A business error as a value: message key and parameters, never ready text.
//!
//! The interface of `shared/refusal/`, read as `shared.refusal`.
const types = @import("domain/shared/refusal/types.zig");
pub const Kind = types.Kind;
pub const Outcome = types.Outcome;
pub const Param = types.Param;
pub const Refusal = types.Refusal;
