//! The dialog of an account: new or changed. Name, then its type and the group it goes under, each a dropdown with a
//! filter. The groups offered are the accounting accounts whose root takes the type (`chart.edit.accepts`), in the
//! chart's order, indented; picking a type the group does not take leaves the group to be chosen again.
//!
//! The interface of `screens/form/account_form/`, for the rest of `screens/`.
const account_form_types = @import("infrastructure/ui/screens/form/account_form/types.zig");
pub const Form = account_form_types.Form;
