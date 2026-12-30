//! The hinter of a font: its functions, its memory, and the size its control value program last ran at. It hints a
//! glyph by running its instructions as FreeType's interpreter version 40 does in backward compatibility: points
//! move only in y, so advances and x stay as scaled.
const std = @import("std");
const Allocator = std.mem.Allocator;

const fonts = @import("infrastructure/ui/gfx/font/font.zig");
const fixed = @import("infrastructure/ui/gfx/font/hint/fixed.zig");
const machine = @import("infrastructure/ui/gfx/font/hint/interpreter.zig");
const load = @import("infrastructure/ui/gfx/font/hint/load.zig");
const state = @import("infrastructure/ui/gfx/font/hint/state.zig");
const tables = @import("infrastructure/ui/gfx/font/hint/tables.zig");
const outlines = @import("infrastructure/ui/gfx/font/outline.zig");

/// One for each font; it keeps what `prep` left at the last size, so another glyph of that size does not run it again.
pub const Hinter = struct {
    font: *const fonts.Font,
    tables: tables.Tables,
    /// The stack, the storage and the control values, in one block.
    values: []i32 = &.{},
    stack: []i32 = &.{},
    /// After `prep`, then the copy one glyph changes.
    storage: [2][]i32 = .{ &.{}, &.{} },
    cvt: [2][]i32 = .{ &.{}, &.{} },
    functions: machine.Functions = .{ .defs = &.{} },
    twilight: [2]state.Points = .{ .{}, .{} },
    /// The graphics state `prep` leaves to the glyphs.
    gs: state.GraphicsState = .{},
    /// The size `prep` last ran at (26.6; 0 for none), and whether it ran to its end.
    size: i32 = 0,
    ready: bool = false,
    work: load.Work = .{},

    /// Runs the font program; null for a font without `maxp` 1.0 or whose font program fails. `font` must outlive it.
    pub fn init(gpa: Allocator, font: *const fonts.Font) Allocator.Error!?Hinter {
        const found = font.hinting orelse return null;
        var self: Hinter = .{ .font = font, .tables = found };
        const stack = @as(usize, found.stack) + 32;
        const storage: usize = found.storage;
        const cvt = found.cvt.len / 2;
        self.values = try gpa.alloc(i32, stack + 2 * storage + 2 * cvt);
        errdefer self.deinit(gpa);
        self.functions.defs = try gpa.alloc(machine.Def, found.functions);
        try self.twilight[0].reset(gpa, @as(usize, found.twilight) + 4);
        try self.twilight[1].reset(gpa, @as(usize, found.twilight) + 4);
        self.stack = self.values[0..stack];
        self.storage = .{ self.values[stack..][0..storage], self.values[stack + storage ..][0..storage] };
        self.cvt = .{ self.values[stack + 2 * storage ..][0..cvt], self.values[stack + 2 * storage + cvt ..][0..cvt] };
        @memset(self.values, 0);
        var ex = self.exec(0, .{});
        ex.mode.subpixel = false;
        ex.program.codes[0] = found.fpgm;
        ex.run(.font) catch {
            self.deinit(gpa);
            return null;
        };
        return self;
    }

    pub fn deinit(self: *Hinter, gpa: Allocator) void {
        gpa.free(self.values);
        gpa.free(self.functions.defs);
        for (&self.twilight) |*points| points.deinit(gpa);
        self.work.deinit(gpa);
    }

    /// An interpreter on copy `which` of the memory, with the twilight zone of that copy and `glyph`.
    pub fn exec(self: *Hinter, which: u1, glyph: state.Zone) machine.Exec {
        return .{
            .stack = .{ .values = self.stack },
            .functions = &self.functions,
            .zones = .{ self.twilight[which].zone(&.{}), glyph },
            .cvt = self.cvt[which],
            .storage = self.storage[which],
            .metrics = .{ .ppem = (self.size + 32) >> 6, .scale = self.scale(), .point_scale = self.scale() },
            .budget = .{ .glyphs = self.font.glyph_count },
            .program = .{ .codes = .{ self.tables.fpgm, self.tables.prep, &.{} } },
        };
    }

    /// From font units to 26.6 at the current size (16.16).
    pub fn scale(self: *const Hinter) i32 {
        return fixed.divFix(self.size, self.font.units_per_em);
    }

    /// Runs the control value program at `size` unless it last ran there; whether it ran to its end. As FreeType,
    /// twice: first without, then with subpixel hinting, the second keeping what the first left.
    fn prepare(self: *Hinter, size: i32) bool {
        if (self.size == size) return self.ready;
        self.size = size;
        self.ready = false;
        @memset(self.storage[0], 0);
        for ([_][][2]i32{ self.twilight[0].cur.items, self.twilight[0].org.items, self.twilight[0].orus.items }) |points| {
            @memset(points, .{ 0, 0 });
        }
        @memset(self.twilight[0].flags.items, 0);
        self.gs = .{};
        self.runPrep(false) catch return false;
        self.runPrep(true) catch return false;
        self.ready = true;
        return true;
    }

    /// The control values scaled, then `prep`; the graphics state it leaves, but for what only glyphs may set.
    fn runPrep(self: *Hinter, subpixel: bool) machine.Error!void {
        const font_scale = self.scale() >> 6;
        for (self.cvt[0], 0..) |*value, n| {
            const unscaled = std.mem.readInt(i16, self.tables.cvt[2 * n ..][0..2], .big);
            value.* = fixed.mulFix(@as(i32, unscaled) * 64, font_scale);
        }
        var ex = self.exec(0, .{});
        ex.gs = self.gs;
        ex.mode.subpixel = subpixel;
        try ex.run(.cvt);
        var gs = ex.gs;
        gs.projection = state.x_axis;
        gs.freedom = state.x_axis;
        gs.dual = state.x_axis;
        gs.rp = .{ 0, 0, 0 };
        gs.gep = .{ 1, 1, 1 };
        gs.loop = 1;
        self.gs = gs;
    }

    /// The outline of `glyph` hinted at `size` (26.6, above 0), in pixels; false when it cannot be: the program of
    /// the size failed or turned hinting off, or the glyph's did.
    pub fn outline(self: *Hinter, gpa: Allocator, glyph: u16, size: i32, out: *outlines.Outline) Allocator.Error!bool {
        if (!self.prepare(size) or self.gs.instruct_control & 1 != 0) return false;
        @memcpy(self.storage[1], self.storage[0]);
        @memcpy(self.cvt[1], self.cvt[0]);
        const from = &self.twilight[0];
        const to = &self.twilight[1];
        @memcpy(to.cur.items, from.cur.items);
        @memcpy(to.org.items, from.org.items);
        @memcpy(to.flags.items, from.flags.items);
        load.glyph(self, gpa, glyph) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => return false,
        };
        try self.work.write(gpa, out);
        return true;
    }
};
