//! The rules of import of a ledger: a line whose name starts with the prefix takes the description, the category and the
//! note the rule has. What a rule may have is of `importing.rule`.
//!
//! The interface of `ledger/rules/`, read as `ledger.rules`.
const types = @import("domain/ledger/rules/types.zig");
pub const Rule = types.Rule;
pub const Rules = types.Rules;
