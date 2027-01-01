//! The dialog of a prefix of the import: new or changed. The prefix, then what it gives to a line whose name starts with
//! it: the description, the category (a dropdown with a filter, whose first option is none) and the note, one of them at
//! least.
//!
//! The interface of `screens/form/prefix_form/`, for the rest of `screens/`.
const types = @import("infrastructure/ui/screens/form/prefix_form/types.zig");
pub const Form = types.Form;
