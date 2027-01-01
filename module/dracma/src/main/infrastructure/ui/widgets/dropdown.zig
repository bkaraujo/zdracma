//! A dropdown: a closed field that shows the option chosen (or a placeholder, muted) and opens its list on a click,
//! Enter, Space or the down arrow. The list floats over the screen at the field, a field over it filtering the options
//! as it is typed (only those whose text has it stay, ignoring case and accents). The arrows move among them, Enter or a click
//! picks, Escape, Tab or a click outside closes it. In a dialog, call `dismiss` before the dialog takes Escape, and
//! describe the list with `popup` once the dialog's card is closed, so it is drawn over the card. More options than fit
//! show a scroll bar. A list of `levels` is a tree: what is typed keeps the groups over what it finds, and an option
//! that is not `pickable` only shows where the others are.
//!
//! The interface of `widgets/dropdown/`, read as `widgets.dropdown`.
const dropdown = @import("infrastructure/ui/widgets/dropdown/dropdown.zig");
pub const dismiss = dropdown.dismiss;
pub const field = dropdown.field;
pub const filtered = dropdown.filtered;
pub const leveled = dropdown.leveled;
pub const popup = dropdown.popup;
const types = @import("infrastructure/ui/widgets/dropdown/types.zig");
pub const Dropdown = types.Dropdown;
pub const Offer = types.Offer;
pub const Option = types.Option;
pub const Shown = types.Shown;
