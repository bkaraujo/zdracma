// public_functions: 24
//! The functions of `toolkit/ui`; the types name the ones that are their methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const commands = @import("infrastructure/ui/gfx.zig").commands;
const Rect = commands.Rect;
const fonts = @import("infrastructure/ui/gfx.zig").font;
const texts = @import("infrastructure/ui/gfx.zig").layout;
const Style = texts.Style;
const ids = @import("infrastructure/ui/toolkit/id.zig");
const Id = ids.Id;
const inputs = @import("infrastructure/ui/toolkit/input.zig");
const layouts = @import("infrastructure/ui/toolkit/layout.zig");
const Box = layouts.Box;
const none = layouts.none;
const types = @import("infrastructure/ui/toolkit/ui/types.zig");
const Error = types.Error;
const Hit = types.Hit;
const Icon = types.Icon;
const Interaction = types.Interaction;
const Key = types.Key;
const Lead = types.Lead;
const Options = types.Options;
const Paint = types.Paint;
const Segment = types.Segment;
const Text = types.Text;
const Ui = types.Ui;
const nobody = types.nobody;

pub fn init(gpa: Allocator, font_list: []const fonts.Font) Ui {
    return .{ .gpa = gpa, .fonts = font_list };
}

pub fn deinit(self: *Ui) void {
    self.nodes.deinit(self.gpa);
    self.marks.deinit(self.gpa);
    self.paints.deinit(self.gpa);
    self.open_nodes.deinit(self.gpa);
    self.seen.deinit(self.gpa);
    self.rects.deinit(self.gpa);
    self.hits.deinit(self.gpa);
    self.focusables.deinit(self.gpa);
    self.input.deinit(self.gpa);
}

pub fn feed(self: *Ui, event: inputs.Event) Allocator.Error!void {
    try self.input.add(self.gpa, event);
}

/// Starts a frame in `area`: the root is a column that fills it.
pub fn begin(self: *Ui, scratch: Allocator, area: Rect, scale: u16) Error!void {
    // In another size, the parts know only where they were in the size before.
    self.unmeasured = if (self.area) |before| !std.meta.eql(before, area) or self.scale != scale else false;
    self.area = area;
    self.scratch = scratch;
    self.scale = scale;
    self.nodes.clearRetainingCapacity();
    self.marks.clearRetainingCapacity();
    self.paints.clearRetainingCapacity();
    self.open_nodes.clearRetainingCapacity();
    self.seen.clearRetainingCapacity();
    self.focusables.clearRetainingCapacity();
    self.clipboard = .{};
    self.holding = .{ .before = self.holding.now };
    self.arrival = .{ .before = self.arrival.now };
    const root = try addNode(self, none, nobody, .{ .width = .{ .fixed = area.w }, .height = .{ .fixed = area.h } });
    self.nodes.items[root].rect = area;
    try self.open_nodes.append(self.gpa, root);
    pointTo(self);
}

/// The part under the pointer, and what a press does: the part under it takes the button, and the focus when it
/// takes that (else the focus is dropped).
fn pointTo(self: *Ui) void {
    self.hover = if (hitAt(self, self.input.pointer)) |hit| hit.id else nobody;
    if (!self.input.pressed) return;
    const hit = hitAt(self, self.input.press_at) orelse Hit{ .id = nobody, .rect = .empty, .focusable = false, .node = none };
    self.active = hit.id;
    self.focus = if (hit.focusable) hit.id else nobody;
}

/// The part drawn last at `at`.
fn hitAt(self: *const Ui, at: ?[2]i32) ?Hit {
    const point = at orelse return null;
    var found: ?Hit = null;
    for (self.hits.items) |hit| {
        if (inside(hit.rect, point)) found = hit;
    }
    return found;
}

/// The frame's area (the root).
pub fn bounds(self: *const Ui) Rect {
    return self.nodes.items[0].rect;
}

/// Logical pixels in physical ones.
pub fn px(self: *const Ui, logical: i32) i32 {
    return @intCast(@divFloor(@as(i64, logical) * self.scale, 120));
}

/// Opens a part whose children follow until `close`.
pub fn open(self: *Ui, key: Key, box: Box) Error!Id {
    const index = try child(self, key, box);
    try self.open_nodes.append(self.gpa, index);
    return self.marks.items[index].id;
}

pub fn close(self: *Ui) Error!void {
    if (self.open_nodes.items.len <= 1) return error.NotOpen;
    _ = self.open_nodes.pop();
}

/// A part with no children.
pub fn leaf(self: *Ui, key: Key, box: Box) Error!Id {
    const index = try child(self, key, box);
    return self.marks.items[index].id;
}

fn current(self: *const Ui) u32 {
    return self.open_nodes.items[self.open_nodes.items.len - 1];
}

pub fn child(self: *Ui, key: Key, box: Box) Error!u32 {
    const parent = current(self);
    const owner = self.marks.items[parent].names;
    const id = switch (key) {
        .name, .within => |name| owner.child(name),
        .index => |index| owner.at(index),
    };
    const made = try addNode(self, parent, id, box);
    if (key == .within) self.marks.items[made].names = owner;
    return made;
}

fn addNode(self: *Ui, parent: u32, id: Id, box: Box) Error!u32 {
    const entry = try self.seen.getOrPut(self.gpa, id);
    if (entry.found_existing) return error.DuplicateId;
    const index = try layouts.add(&self.nodes, self.gpa, parent, box);
    entry.value_ptr.* = index;
    try self.marks.append(self.gpa, .{ .id = id, .names = id });
    return index;
}

/// The last part made.
fn last(self: *const Ui) u32 {
    return @intCast(self.nodes.items.len - 1);
}

/// Paints on the last part made, over what it already paints and under its children.
pub fn paint(self: *Ui, value: Paint) Error!void {
    const index: u32 = @intCast(self.paints.items.len);
    try self.paints.append(self.gpa, .{ .paint = value });
    const mark = &self.marks.items[last(self)];
    if (mark.last == none) mark.first = index else self.paints.items[mark.last].next = index;
    mark.last = index;
}

/// How the last part made is laid out, to change once what the user did to it is known (a scroll).
pub fn shape(self: *Ui) *Box {
    return &self.nodes.items[last(self)].box;
}

/// The children of the last part made are cut to it.
pub fn clip(self: *Ui) void {
    self.marks.items[last(self)].clip = true;
}

/// What the user does to the last part made.
pub fn interact(self: *Ui, options: Options) Error!Interaction {
    const mark = &self.marks.items[last(self)];
    mark.options = options;
    if (options.focusable) {
        try self.focusables.append(self.gpa, mark.id);
        lead(self, mark.id, options.lead);
    }
    const id = mark.id;
    const held = self.active == id and self.active != nobody;
    return .{
        .hovered = self.hover == id,
        .pressed = held and self.input.pressed,
        .held = held and self.input.down,
        .clicked = held and self.input.released and self.hover == id,
        .focused = self.focus == id and self.focus != nobody,
    };
}

/// The text goes to the clipboard when the frame ends.
pub fn copy(self: *Ui, text: []const u8) Allocator.Error!void {
    self.clipboard.copy = try self.scratch.dupe(u8, text);
}

/// The clipboard's text is asked for; it comes as a `paste` event.
pub fn paste(self: *Ui) void {
    self.clipboard.paste = true;
    self.input.asker = self.focus;
}

/// The wheel's move when the pointer is over the part `id` (where it was in the frame before) and nothing drawn over
/// it takes the pointer (a dialog, a drawer, an open list); taken, so the parts around it do not move too.
pub fn takeScroll(self: *Ui, id: Id) [2]i32 {
    const placed = self.rects.get(id) orelse return .{ 0, 0 };
    const point = self.input.pointer orelse return .{ 0, 0 };
    if (!inside(placed.rect, point)) return .{ 0, 0 };
    if (hitAt(self, point)) |hit| if (hit.node > placed.end) return .{ 0, 0 };
    const by = self.input.scroll;
    self.input.scroll = .{ 0, 0 };
    return by;
}

/// Only the parts described from now on take the focus by Tab (a dialog over the screen). A surface given by
/// `name` that was not there in the frame before also takes the keyboard at the end of the frame: its first field,
/// or else its action.
pub fn trapFocus(self: *Ui, name: ?[]const u8) void {
    if (name) |shown| self.arrival = .{ .now = nobody.child(shown), .before = self.arrival.before };
    self.focusables.clearRetainingCapacity();
    self.holding.now = true;
}

fn lead(self: *Ui, id: Id, as: Lead) void {
    if (self.arrival.now == nobody) return;
    switch (as) {
        .none => {},
        .field => if (self.arrival.field == nobody) {
            self.arrival.field = id;
        },
        .action => if (self.arrival.action == nobody) {
            self.arrival.action = id;
        },
    }
}

/// The keyboard goes to what leads the surface that just showed.
fn land(self: *Ui) void {
    const arrival = self.arrival;
    if (arrival.now == nobody or arrival.now == arrival.before) return;
    const found = if (arrival.field != nobody) arrival.field else arrival.action;
    if (found != nobody) self.focus = found;
}

/// Where the part was in the frame before.
pub fn rectOf(self: *const Ui, id: Id) ?Rect {
    return if (self.rects.get(id)) |placed| placed.rect else null;
}

/// The size of `text` on one line; the spaces at its end do not count (`penAfter` counts them).
pub fn measure(self: *const Ui, text: []const u8, style: Style) Error![2]i32 {
    const laid = try texts.layout(self.scratch, try font(self, style), style, text, .{ .ellipsis = false });
    return .{ laid.width, laid.height };
}

fn font(self: *const Ui, style: Style) Error!*const fonts.Font {
    const index = @intFromEnum(style.font);
    if (index >= self.fonts.len) return error.UnknownFont;
    return &self.fonts[index];
}

/// Lays the frame out, writes its commands into `list`, and keeps where each part is for the next.
pub fn end(self: *Ui, list: *commands.List) Error!void {
    if (self.open_nodes.items.len != 1) return error.StillOpen;
    layouts.arrange(self.nodes.items, 0, self.nodes.items[0].rect);
    try emit(self, list, 0, self.nodes.items[0].rect);
    try remember(self);
    traverse(self);
    land(self);
    if (self.input.released or !self.input.down) self.active = nobody;
    self.input.next();
}

pub fn emit(self: *Ui, list: *commands.List, index: u32, visible: Rect) Error!void {
    const node = self.nodes.items[index];
    self.marks.items[index].visible = node.rect.intersect(visible);
    const mark = self.marks.items[index];
    var painted = mark.first;
    while (painted != none) : (painted = self.paints.items[painted].next) try draw(self, list, node.rect, self.paints.items[painted].paint);
    const clipped = mark.clip and node.first != none;
    if (clipped) try list.pushClip(self.scratch, node.rect);
    var child_index = node.first;
    const inner = if (mark.clip) mark.visible else visible;
    while (child_index != none) : (child_index = self.nodes.items[child_index].next) try emit(self, list, child_index, inner);
    if (clipped) try list.popClip(self.scratch);
}

fn draw(self: *Ui, list: *commands.List, rect: Rect, value: Paint) Error!void {
    switch (value) {
        .fill => |fill| try list.fill(self.scratch, .{ .rect = rect, .radius = fill.radius, .color = fill.color }),
        .border => |border| {
            try list.border(self.scratch, .{ .rect = rect, .radius = border.radius, .width = border.width, .color = border.color });
        },
        .bar => |bar| {
            const band: Rect = .{ .x = rect.x +| bar.x, .y = rect.y, .w = bar.width, .h = rect.h };
            try list.fill(self.scratch, .{ .rect = band, .color = bar.color });
        },
        .text => |text| try drawText(self, list, rect, text),
        .patch => |patch| {
            const from = place(rect, .{ patch.span.left, patch.span.top });
            const to = place(rect, .{ patch.span.right, patch.span.bottom });
            const area: Rect = .{ .x = from[0], .y = from[1], .w = to[0] -| from[0], .h = to[1] -| from[1] };
            try list.fill(self.scratch, .{ .rect = area, .radius = patch.radius, .color = patch.color });
        },
        .segment => |segment| try drawSegment(self, list, rect, segment),
        .icon => |icon| try drawIcon(self, list, rect, icon),
        .image => |id| try list.image(self.scratch, .{ .id = id, .dest = rect }),
    }
}

fn drawSegment(self: *Ui, list: *commands.List, rect: Rect, segment: Segment) Error!void {
    const from = place(rect, segment.from);
    const to = place(rect, segment.to);
    const width: commands.Fixed = @as(commands.Fixed, segment.width) * 64;
    try list.line(self.scratch, .{ .from = fixed(from), .to = fixed(to), .width = width, .color = segment.color });
}

/// The icon's square has its pen at its bottom left: the icon's units go from there, up and right.
fn drawIcon(self: *Ui, list: *commands.List, rect: Rect, icon: Icon) Error!void {
    const side = std.math.clamp(@min(rect.w, rect.h), 0, 1023);
    const square: Rect = .{ .x = rect.x +| @divFloor(rect.w -| side, 2), .y = rect.y +| @divFloor(rect.h -| side, 2), .w = side, .h = side };
    const glyph = @intFromEnum(icon.icon);

    const icons = @import("infrastructure/ui/gfx.zig").icons;
    const key: commands.GlyphKey = .{ .font = icons.font, .glyph = glyph, .size = @intCast(side * 64), .scale = 120, .subpixel = 0 };
    try list.glyph(self.scratch, .{ .key = key, .origin = .{ square.x, square.y +| side }, .bounds = square.outset(1), .color = icon.color });
}

/// The pixel at fractions `at` of `rect`.
fn place(rect: Rect, at: [2]f32) [2]i32 {
    const x: f32 = @round(std.math.clamp(at[0], 0, 1) * @as(f32, @floatFromInt(rect.w)));
    const y: f32 = @round(std.math.clamp(at[1], 0, 1) * @as(f32, @floatFromInt(rect.h)));
    return .{ rect.x +| @as(i32, @intFromFloat(x)), rect.y +| @as(i32, @intFromFloat(y)) };
}

fn fixed(point: [2]i32) commands.Point {
    return .{ .x = point[0] *| 64, .y = point[1] *| 64 };
}

fn drawText(self: *Ui, list: *commands.List, rect: Rect, text: Text) Error!void {
    const options: texts.Options = .{ .max_width = rect.w, .max_lines = text.max_lines, .wrap = text.wrap, .alignment = text.alignment };
    const laid = try texts.layout(self.scratch, try font(self, text.style), text.style, text.text, options);
    const top = if (text.middle) rect.y +| @divFloor(rect.h -| laid.height, 2) else rect.y;
    try texts.emit(list, self.scratch, laid, text.style, .{ rect.x, top }, text.color);
}

fn remember(self: *Ui) Allocator.Error!void {
    self.rects.clearRetainingCapacity();
    self.hits.clearRetainingCapacity();
    for (self.nodes.items, self.marks.items, 0..) |node, mark, index| {
        const at: u32 = @intCast(index);
        try self.rects.put(self.gpa, mark.id, .{ .rect = node.rect, .end = endOf(self, at) });
        const options = mark.options orelse continue;
        try self.hits.append(self.gpa, .{ .id = mark.id, .rect = mark.visible, .focusable = options.focusable, .node = at });
    }
}

/// The last node inside `index`, itself without children: a part comes before what is in it.
fn endOf(self: *const Ui, index: u32) u32 {
    var found = index;
    while (self.nodes.items[found].last != none) found = self.nodes.items[found].last;
    return found;
}

/// Tab and Shift+Tab not taken by a part move the focus; a focus whose part is gone is dropped.
fn traverse(self: *Ui) void {
    const parts = self.focusables.items;
    self.input.tabbed = false;
    const at = std.mem.indexOfScalar(Id, parts, self.focus);
    if (at == null) self.focus = nobody;
    if (parts.len == 0) return;
    const forward = self.input.take(.tab, .{});
    const backward = self.input.take(.tab, .{ .shift = true });
    if (forward == backward) return;
    self.input.tabbed = true;
    const index = at orelse if (forward) parts.len - 1 else 0;
    self.focus = parts[if (forward) (index + 1) % parts.len else (index + parts.len - 1) % parts.len];
}

fn inside(rect: Rect, at: [2]i32) bool {
    return at[0] >= rect.x and at[1] >= rect.y and at[0] < rect.right() and at[1] < rect.bottom();
}

/// Where the pen is after `text` on one line, the spaces at its end included: where a caret goes.
pub fn penAfter(ui: *const Ui, text: []const u8, style: Style) Error!i32 {
    const measures = @import("infrastructure/ui/gfx.zig").measure;
    return measures.measure(try font(ui, style), style, text);
}

/// Whether the pointer going to `at` (null: out of the area) changes what is shown: the button is held (a drag), or the
/// part under the pointer is another one.
pub fn stirs(ui: *const Ui, at: ?[2]i32) bool {
    if (ui.input.down) return true;
    const under = if (hitAt(ui, at)) |hit| hit.id else nobody;
    return under != ui.hover;
}
