//! The types of `toolkit/ui`. The functions are in `ui.zig`; a type names the ones that are its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const commands = @import("infrastructure/ui/gfx.zig").commands;
const Color = commands.Color;
const Rect = commands.Rect;
const fonts = @import("infrastructure/ui/gfx.zig").font;
const icons = @import("infrastructure/ui/gfx.zig").icons;
const texts = @import("infrastructure/ui/gfx.zig").layout;
const Style = texts.Style;
const ids = @import("infrastructure/ui/toolkit/id.zig");
const Id = ids.Id;
const inputs = @import("infrastructure/ui/toolkit/input.zig");
const layouts = @import("infrastructure/ui/toolkit/layout.zig");
const none = layouts.none;
const uis = @import("infrastructure/ui/toolkit/ui/ui.zig");

/// No part: the root takes no input.
pub const nobody: Id = .root;

/// How a part is named among its siblings. What is opened in a part `within` is named as its sibling, as if the part were
/// not there (the content of a dialog that scrolls).
pub const Key = union(enum) { name: []const u8, index: usize, within: []const u8 };

/// A color over the whole part, its corners rounded by `radius`.
pub const Fill = struct { color: Color, radius: u16 = 0 };

/// A line around the part, `width` thick, its corners rounded by `radius`.
pub const Border = struct { color: Color, width: u16 = 1, radius: u16 = 0 };

/// A band the part's height, `x` pixels from its left (a caret, a selection).
pub const Bar = struct { x: i32, width: i32, color: Color };

/// Text inside the part: cut with an ellipsis to its width, on one line unless `wrap`.
pub const Text = struct {
    text: []const u8,
    style: Style,
    color: Color,
    alignment: texts.Align = .left,
    /// Centered on the height (else at the top).
    middle: bool = true,
    wrap: bool = false,
    max_lines: u16 = 0,
};

/// A place inside the part, each side a fraction of its width or height from its left or top (charts).
pub const Span = struct { left: f32, top: f32, right: f32, bottom: f32 };

/// A fill over `span` of the part.
pub const Patch = struct { span: Span, color: Color, radius: u16 = 0 };

/// A line between two points given as fractions of the part (x, y); `width` in pixels.
pub const Segment = struct { from: [2]f32, to: [2]f32, width: u16, color: Color };

/// An icon of `gfx/icons.zig` in `color`, a square as big as the part's shorter side, centered.
pub const Icon = struct { icon: icons.Icon, color: Color };

/// `image` fills the part.
pub const Paint = union(enum) {
    fill: Fill,
    border: Border,
    bar: Bar,
    text: Text,
    patch: Patch,
    segment: Segment,
    icon: Icon,
    image: commands.ImageId,
};

/// What the user does to a part on this frame, told by where the part was in the frame before.
pub const Interaction = struct {
    hovered: bool = false,
    /// The button went down on it in this frame.
    pressed: bool = false,
    /// The button is held, having gone down on it.
    held: bool = false,
    /// Released over it, having gone down on it.
    clicked: bool = false,
    focused: bool = false,
};

/// What a part is to a surface that just showed (`arrive`): its first field takes the keyboard, or else its action.
pub const Lead = enum { none, field, action };

/// How a part takes input; a `focusable` one takes the keyboard, by a press or by Tab.
pub const Options = struct { focusable: bool = false, lead: Lead = .none };

/// The surface that takes the keyboard when it shows (a dialog, Entrar): which one, in this frame and in the one
/// before, and the first field and action described in it.
const Arrival = struct { now: Id = nobody, before: Id = nobody, field: Id = nobody, action: Id = nobody };

/// What the app is asked to do with the system's clipboard once the frame ends.
pub const Clipboard = struct { copy: ?[]const u8 = null, paste: bool = false };

/// `DuplicateId`: two parts of a frame have the same id. `UnknownFont`: a style of a font the UI does not have.
/// `NotOpen`: a `close` without its `open`. `StillOpen`: the frame ended with a part open.
pub const Error = error{ DuplicateId, UnknownFont, NotOpen, StillOpen } || commands.Error || Allocator.Error || fonts.Error;

/// What a node is besides its box: its id and its paints.
const Mark = struct {
    id: Id,
    /// What its children are named after.
    names: Id,
    /// What its clipping ancestors let be seen (and be pointed at).
    visible: Rect = .empty,
    first: u32 = none,
    last: u32 = none,
    clip: bool = false,
    options: ?Options = null,
};

/// A paint, and the place in `Ui.paints` of the next one of the same part (`none` after the last).
const Painted = struct { paint: Paint, next: u32 = none };

/// A part that took input in the frame before, in the order drawn.
pub const Hit = struct { id: Id, rect: Rect, focusable: bool, node: u32 };

/// Where a part was in the frame before, and the last node inside it.
const Placed = struct { rect: Rect, end: u32 };

/// Whether the keyboard is of something open over the screen (a dialog, a drawer, a list, a cell being edited), which
/// says so as it is described: in this frame, and in the one before. The shortcuts of the shell, which come first, wait.
const Holding = struct { now: bool = false, before: bool = false };

// fields: 21
pub const Ui = struct {
    gpa: Allocator,
    fonts: []const fonts.Font,
    /// Of the frame: the arena, the screen's scale (1/120) and the area.
    scratch: Allocator = undefined,
    scale: u16 = 120,
    area: ?Rect = null,
    nodes: std.ArrayList(layouts.Node) = .empty,
    marks: std.ArrayList(Mark) = .empty,
    paints: std.ArrayList(Painted) = .empty,
    open_nodes: std.ArrayList(u32) = .empty,
    /// The node of each id of the frame.
    seen: std.AutoHashMapUnmanaged(Id, u32) = .empty,
    /// Of the frame before: where each part was, and the ones that took input.
    rects: std.AutoHashMapUnmanaged(Id, Placed) = .empty,
    hits: std.ArrayList(Hit) = .empty,
    focusables: std.ArrayList(Id) = .empty,
    input: inputs.Frame = .{},
    hover: Id = nobody,
    active: Id = nobody,
    focus: Id = nobody,
    clipboard: Clipboard = .{},
    holding: Holding = .{},
    arrival: Arrival = .{},
    /// A part of this frame was described before it knew its size, which it needs to show what it has: the app describes
    /// the frame again, once laid out.
    unmeasured: bool = false,

    pub const init = uis.init;
    pub const deinit = uis.deinit;
    pub const feed = uis.feed;
    pub const begin = uis.begin;
    pub const bounds = uis.bounds;
    pub const px = uis.px;
    pub const open = uis.open;
    pub const close = uis.close;
    pub const leaf = uis.leaf;
    pub const child = uis.child;
    pub const paint = uis.paint;
    pub const shape = uis.shape;
    pub const clip = uis.clip;
    pub const interact = uis.interact;
    pub const copy = uis.copy;
    pub const paste = uis.paste;
    pub const takeScroll = uis.takeScroll;
    pub const trapFocus = uis.trapFocus;
    pub const rectOf = uis.rectOf;
    pub const measure = uis.measure;
    pub const end = uis.end;
    pub const emit = uis.emit;
};
