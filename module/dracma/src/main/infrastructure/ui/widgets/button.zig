//! Buttons, links and check boxes: a click, or Enter/Space while focused, acts.
//!
//! The interface of `widgets/button/`, read as `widgets.button`.
const button_of = @import("infrastructure/ui/widgets/button/button.zig");
pub const activated = button_of.activated;
pub const button = button_of.button;
pub const checkbox = button_of.checkbox;
pub const checkboxOf = button_of.checkboxOf;
pub const cutLink = button_of.cutLink;
pub const link = button_of.link;
pub const outline = button_of.outline;
pub const ring = button_of.ring;
pub const shade = button_of.shade;
const types = @import("infrastructure/ui/widgets/button/types.zig");
pub const Check = types.Check;
pub const Kind = types.Kind;
pub const Options = types.Options;
