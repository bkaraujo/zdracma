//! The review of a document read on Importação: the file and what it is, the account it goes into, whether its lines
//! add up to the total it declares, each line with where it goes and whether it is imported, and the foot with how
//! many lines go and the button that writes them. Nothing is written before that button.
//!
//! The interface of `screens/form/importing_review/`, for the rest of `screens/`.
const importing_review = @import("infrastructure/ui/screens/form/importing_review/importing_review.zig");
pub const build = importing_review.build;
pub const categories = importing_review.categories;
pub const issuerName = importing_review.issuerName;
pub const placeOf = importing_review.placeOf;
pub const popup = importing_review.popup;
pub const situation = importing_review.situation;
const types = @import("infrastructure/ui/screens/form/importing_review/types.zig");
pub const Choice = types.Choice;
pub const Chosen = types.Chosen;
pub const Edits = types.Edits;
pub const Fitting = types.Fitting;
pub const Offered = types.Offered;
pub const Pressed = types.Pressed;
pub const Shown = types.Shown;
