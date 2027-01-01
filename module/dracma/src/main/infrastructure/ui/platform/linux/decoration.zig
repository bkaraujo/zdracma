//! The window's own decoration: GNOME does not draw a title bar, so the client does (a compositor that does, like KDE's,
//! is asked to, and this is not drawn). Layout and hit testing are in logical pixels, as the compositor's window is;
//! drawing is in physical ones, at the scale of the surface (1/120).
//!
//! The interface of `platform/linux/decoration/`, for the rest of `platform/`.
const decoration = @import("infrastructure/ui/platform/linux/decoration/decoration.zig");
pub const build = decoration.build;
pub const button_width = decoration.button_width;
pub const content = decoration.content;
pub const edge = decoration.edge;
pub const grab = decoration.grab;
pub const hit = decoration.hit;
pub const pixels = decoration.pixels;
pub const titleWidth = decoration.titleWidth;
pub const title_height = decoration.title_height;
pub const title_margin = decoration.title_margin;
const types = @import("infrastructure/ui/platform/linux/decoration/types.zig");
pub const Frame = types.Frame;
pub const Part = types.Part;
pub const Title = types.Title;
pub const View = types.View;
