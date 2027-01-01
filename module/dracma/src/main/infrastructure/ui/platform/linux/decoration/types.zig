//! The types of `platform/linux/decoration`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const commands = @import("infrastructure/ui/gfx.zig").commands;
const Color = commands.Color;
const layouts = @import("infrastructure/ui/gfx.zig").layout;

/// What a point of the window is on: `none` is outside, `content` the app's area, the sides and corners resize.
pub const Part = enum { none, content, title, close, maximize, minimize, top, bottom, left, right, top_left, top_right, bottom_left, bottom_right };

/// What the decoration depends on: the window's size in logical pixels and its state.
pub const Frame = struct { width: i32, height: i32, maximized: bool = false, active: bool = true };

/// The title and where it is cut: set in the font of the bar, in physical pixels.
pub const Title = struct { laid: layouts.Laid, style: layouts.Style };

/// What is drawn: the frame, the scale of the surface and the part under the pointer.
pub const View = struct { frame: Frame, scale: u16, hover: Part = .none };

/// Where the commands go, and with what ink and scale.
pub const Pen = struct { list: *commands.List, scratch: Allocator, ink: Color, scale: u16 };
