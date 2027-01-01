//! The layout of a tree of boxes in rows and columns, in physical pixels: each box measures what it needs (its
//! content, or its children with the gaps and its padding), then gets a rectangle from its parent. Along the parent's
//! axis a box is as big as it needs (`fit`), of a fixed size, or grows (`grow`) to share the room left by weight; across
//! it a box is aligned or stretched. Nothing shrinks below what it needs, but a box that says so (`shrinks`): what does not
//! fit overflows, and the parent may clip it.
//!
//! The interface of `toolkit/layout/`, for the rest of `toolkit/`.
const layout = @import("infrastructure/ui/toolkit/layout/layout.zig");
pub const add = layout.add;
pub const arrange = layout.arrange;
const types = @import("infrastructure/ui/toolkit/layout/types.zig");
pub const Align = types.Align;
pub const Axis = types.Axis;
pub const Box = types.Box;
pub const Insets = types.Insets;
pub const Justify = types.Justify;
pub const Node = types.Node;
pub const Size = types.Size;
pub const none = types.none;
