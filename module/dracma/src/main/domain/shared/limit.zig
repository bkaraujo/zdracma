//! A business limit, declared once in the domain: the code checks with it and the build reads it (`build/rules/limits.zig`):
//! it is listed in `docs/LIMITES.md` with the same numbers, and some rule of the domain applies it.
//!
//! The interface of `shared/limit/`, read as `shared.limit`.
const types = @import("domain/shared/limit/types.zig");
pub const Limit = types.Limit;
