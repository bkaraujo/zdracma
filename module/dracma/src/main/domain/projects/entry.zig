//! A transaction and the items of its legs, decided as one: a refusal of either writes nothing.
//!
//! The interface of `projects/entry/`, read as `projects.entry`.
const decide_of = @import("domain/projects/entry/decide.zig");
pub const apply = decide_of.apply;
pub const entry = decide_of.entry;
const types = @import("domain/projects/entry/types.zig");
pub const Change = types.Change;
pub const Spec = types.Spec;
