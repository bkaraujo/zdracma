//! The UI in immediate mode: on each event the app describes the whole screen again, between `begin` and `end`, as a
//! tree of boxes (`open`/`close`, `leaf`) with what each paints; `end` lays the tree out and writes the commands. A part
//! is known by its id (its parent's and a key), so what the user does to it (`interact`) carries over frames: the
//! pointer is tested against where the parts were in the frame before. Tab and Shift+Tab move the keyboard focus
//! through the parts that take it, in the order they are described.
//!
//! The interface of `toolkit/ui/`, read as `toolkit.ui`.
const commands = @import("infrastructure/ui/gfx.zig").commands;
pub const Color = commands.Color;
const texts = @import("infrastructure/ui/gfx.zig").layout;
pub const Style = texts.Style;
pub const TextAlign = texts.Align;
const ids = @import("infrastructure/ui/toolkit/id.zig");
pub const Id = ids.Id;
const layouts = @import("infrastructure/ui/toolkit/layout.zig");
pub const Axis = layouts.Axis;
pub const Box = layouts.Box;
pub const Insets = layouts.Insets;
pub const Justify = layouts.Justify;
pub const Size = layouts.Size;
pub const none = layouts.none;
const types = @import("infrastructure/ui/toolkit/ui/types.zig");
pub const Bar = types.Bar;
pub const Border = types.Border;
pub const Clipboard = types.Clipboard;
pub const Error = types.Error;
pub const Fill = types.Fill;
pub const Icon = types.Icon;
pub const Interaction = types.Interaction;
pub const Key = types.Key;
pub const Lead = types.Lead;
pub const Options = types.Options;
pub const Paint = types.Paint;
pub const Patch = types.Patch;
pub const Segment = types.Segment;
pub const Span = types.Span;
pub const Text = types.Text;
pub const Ui = types.Ui;
pub const nobody = types.nobody;
const uis = @import("infrastructure/ui/toolkit/ui/ui.zig");
pub const penAfter = uis.penAfter;
pub const stirs = uis.stirs;
