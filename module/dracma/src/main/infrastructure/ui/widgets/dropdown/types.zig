//! The types of `widgets/dropdown`. The functions are in `dropdown.zig`; a type names the ones that are its methods.
const uis = @import("infrastructure/ui/toolkit.zig").ui;
const dropdown = @import("infrastructure/ui/widgets/dropdown/dropdown.zig");
const editors = @import("infrastructure/ui/widgets/editor.zig");
const lists = @import("infrastructure/ui/widgets/list.zig");

/// An option: its text and how deep it sits under groups (indented; the ones at the top in bold). One that is not
/// `pickable` is only shown, muted.
pub const Option = struct { text: []const u8, depth: usize = 0, pickable: bool = true };

/// The state of a dropdown, which the app keeps between frames; the option chosen is not here, but in `Shown`.
pub const Dropdown = struct {
    open: bool = false,
    /// The list opened on this frame: its filter takes the keyboard.
    fresh: bool = false,
    filter: editors.Editor,
    scroll: lists.Scroll = .{},
    /// The option the keyboard is on, among those shown.
    cursor: usize = 0,
    /// The cursor last brought into sight: the list only moves by itself when the cursor does, so the wheel and the
    /// scroll bar are free to leave it.
    revealed: ?usize = null,
    /// The closed field, which takes the keyboard back when an option is picked or Escape closes the list.
    anchor: uis.Id = uis.nobody,

    pub const init = dropdown.init;
    pub const deinit = dropdown.deinit;
    pub const reset = dropdown.reset;
    pub const close = dropdown.close;
};

/// What the closed field shows: the option chosen (its index in the options), or the placeholder.
pub const Shown = struct { chosen: ?usize, options: []const Option, placeholder: []const u8 };

/// What the list offers, what it says when the filter leaves nothing, and whether the options are a tree in its order.
pub const Offer = struct { options: []const Option, none: []const u8, levels: bool = false };

/// Where the list goes, in physical pixels: the padding that puts it there in a layer over the screen, and its width.
pub const Place = struct { padding: uis.Insets, width: i32 };

/// The options in sight, by their indexes.
pub const Listed = struct {
    options: []const Option,
    indexes: []const usize,
    /// The list was there in the frame before: until then its height is not known, and it does not scroll.
    placed: bool,
};
