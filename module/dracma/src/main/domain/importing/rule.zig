//! Rules of import: a line whose name starts with the prefix takes the description, the category and the note the rule
//! has.
//!
//! The interface of `importing/rule/`, read as `importing.rule`.
const rules_of = @import("domain/importing/rule/rules.zig");
pub const delete = rules_of.delete;
pub const isCategory = rules_of.isCategory;
pub const prefix_max = rules_of.prefix_max;
pub const prefix_min = rules_of.prefix_min;
pub const rule_prefix = rules_of.rule_prefix;
pub const save = rules_of.save;
pub const update = rules_of.update;
const types = @import("domain/importing/rule/types.zig");
pub const Rule = types.Rule;
pub const Rules = types.Rules;
pub const Spec = types.Spec;
