//! `zig build bench-app [-Doptimize=…]`: the time of the app's frames on a 1920 × 1080 window with the example book, as
//! the Linux window draws them (describe and lay out, decoration aside, damage, CPU backend): the first frame of each
//! screen, a frame with nothing changed, the change of theme both ways, and the drawer of the statement coming in. Out
//! of the tests and the CI.
const std = @import("std");

const commands = @import("infrastructure/ui/gfx/commands.zig");
const surfaces = @import("infrastructure/ui/gfx/cpu/surface.zig");
const fonts = @import("infrastructure/ui/gfx/font/font.zig");
const glyph_cache = @import("infrastructure/ui/gfx/glyphs.zig");
const sources = @import("infrastructure/ui/gfx/sources.zig");
const platforms = @import("infrastructure/ui/platform/app.zig");
const applications = @import("infrastructure/ui/shell/app.zig");

const width = 1920;
const height = 1080;

const Bench = struct {
    io: std.Io,
    gpa: std.mem.Allocator,
    application: *applications.Application,
    font_list: *[2]fonts.Font,
    glyphs: *glyph_cache.Glyphs,
    surface: surfaces.Surface,
    previous: *std.ArrayList(commands.Command),
    scratch: *std.heap.ArenaAllocator,

    fn now(self: Bench) i96 {
        return std.Io.Clock.awake.now(self.io).nanoseconds;
    }

    /// One frame, timed by stage; prints a line.
    fn frame(self: Bench, label: []const u8) !void {
        _ = self.scratch.reset(.retain_capacity);
        const a = self.scratch.allocator();
        const t0 = self.now();
        const frame_in: platforms.Frame = .{ .area = self.surface.rect(), .scale = 120, .fonts = self.font_list, .now = time };
        const list = try self.application.app().draw(a, frame_in);
        const t1 = self.now();
        self.glyphs.beginFrame();
        var dirty: std.ArrayList(commands.Rect) = .empty;

        const damage = @import("infrastructure/ui/gfx/damage.zig");
        try damage.diff(a, self.previous.items, list, self.surface.rect(), .{}, &dirty);
        const t2 = self.now();
        const background: commands.Color = .{ .r = 255, .g = 255, .b = 255, .a = 255 };
        const before = self.glyphs.rasterized;

        const cpu = @import("infrastructure/ui/gfx/cpu/render.zig");
        cpu.render(self.surface, list, dirty.items, .{ .glyphs = self.glyphs.source(), .images = none, .background = background });
        const t3 = self.now();
        self.previous.clearRetainingCapacity();
        try self.previous.appendSlice(self.gpa, list);
        var area: i64 = 0;
        for (dirty.items) |rect| area += rect.area();
        std.debug.print("{s:<28} draw {d:>8.2} ms  diff {d:>7.2} ms  render {d:>8.2} ms  cmds {d:>6}  dirty {d:>3}% glyphs+{d}\n", .{
            label,                    ms(t1 - t0), ms(t2 - t1), ms(t3 - t2), list.len,
            @divTrunc(area * 100, width * height), self.glyphs.rasterized - before,
        });
    }
};

fn ms(ns: i96) f64 {
    return @as(f64, @floatFromInt(ns)) / 1e6;
}

fn noPixels(_: *anyopaque, _: commands.ImageId) ?sources.ImagePixels {
    return null;
}

var nothing: u8 = 0;
/// The time of the frames, in milliseconds.
var time: i64 = 0;
const host: platforms.Host = .{ .context = &nothing, .copyFn = copy, .pasteFn = paste };

fn copy(_: *anyopaque, _: []const u8) anyerror!bool {
    return true;
}

fn paste(_: *anyopaque) anyerror!void {}

const none: sources.ImageSource = .{ .context = &nothing, .pixelsFn = noPixels };

pub fn main(init: std.process.Init) !void {
    const gpa = init.gpa;
    const io = init.io;

    const embedded = @import("infrastructure/ui/gfx/font/embedded.zig");
    var font_list: [2]fonts.Font = .{ try .parse(embedded.regular), try .parse(embedded.bold) };
    var glyphs: glyph_cache.Glyphs = try .init(gpa, &font_list, 512, 512);
    defer glyphs.deinit();
    const pixels = try gpa.alloc(u32, width * height);
    defer gpa.free(pixels);
    var application: applications.Application = .init(gpa);
    defer application.deinit();
    application.start(.{ .year = 2026, .month = 12, .day = 15 });
    var scratch: std.heap.ArenaAllocator = .init(gpa);
    defer scratch.deinit();
    const dir_path = "zig-out/bench-book";
    std.Io.Dir.cwd().deleteTree(io, dir_path) catch {};
    try std.Io.Dir.cwd().createDirPath(io, dir_path);
    const dir = try std.Io.Dir.cwd().openDir(io, dir_path, .{});

    const books = @import("infrastructure/ui/shell/book.zig");
    application.book = try books.Book.open(gpa, io, dir, scratch.allocator(), @splat(7), @splat(8));
    var keep: std.heap.ArenaAllocator = .init(gpa);
    defer keep.deinit();

    const samples = @import("infrastructure/ui/shell/sample.zig");
    try samples.fill(&application.book.?, keep.allocator(), application.today);
    var previous: std.ArrayList(commands.Command) = .empty;
    defer previous.deinit(gpa);
    const bench: Bench = .{
        .io = io,
        .gpa = gpa,
        .application = &application,
        .font_list = &font_list,
        .glyphs = &glyphs,
        .surface = .{ .pixels = pixels, .width = width, .height = height, .stride = width },
        .previous = &previous,
        .scratch = &scratch,
    };

    const shells = @import("infrastructure/ui/shell/shell.zig");

    for ([_]shells.Choice{ .light, .dark }) |scheme| {
        application.shell.choice = scheme;
        for (std.enums.values(shells.Screen)) |screen| {
            if (screen == .gallery) continue;
            application.shell.screen = screen;
            var label: [64]u8 = undefined;
            try bench.frame(try std.fmt.bufPrint(&label, "{t} {t} (first)", .{ scheme, screen }));
            try bench.frame(try std.fmt.bufPrint(&label, "{t} {t} (same)", .{ scheme, screen }));
        }
    }
    application.shell.screen = .budget;
    application.shell.choice = .light;
    try bench.frame("budget");

    const uis = @import("infrastructure/ui/toolkit/ui.zig");
    for ([_][]const u8{ "dark", "light", "dark", "light" }) |name| {
        const id = uis.Id.root.child("shell").child("side").child("footer").child("scheme").child(name);
        const where = application.ui.rectOf(id) orelse return error.NoButton;
        const x = where.x + 6;
        const y = where.y + @divFloor(where.h, 2);
        var label: [64]u8 = undefined;
        _ = try application.app().event(.{ .pointer_motion = .{ .x = x, .y = y } }, host);
        try bench.frame(try std.fmt.bufPrint(&label, "click {s}: hover", .{name}));
        _ = try application.app().event(.{ .button = .{ .button = .left, .pressed = true, .x = x, .y = y, .modifiers = .{} } }, host);
        try bench.frame(try std.fmt.bufPrint(&label, "click {s}: press", .{name}));
        _ = try application.app().event(.{ .button = .{ .button = .left, .pressed = false, .x = x, .y = y, .modifiers = .{} } }, host);
        try bench.frame(try std.fmt.bufPrint(&label, "click {s}: release", .{name}));
        try bench.frame(try std.fmt.bufPrint(&label, "click {s}: after", .{name}));
    }
    for (std.enums.values(shells.Screen)) |screen| {
        if (screen == .gallery) continue;
        application.shell.screen = screen;
        try bench.frame("screen");
        var label: [64]u8 = undefined;
        for ([_]shells.Choice{ .light, .dark, .light }) |scheme| {
            application.shell.choice = scheme;
            try bench.frame(try std.fmt.bufPrint(&label, "{t} to {t}", .{ screen, scheme }));
        }
    }
    try drawer(bench);
}

/// The drawer of a purchase in 12 installments, as it comes in, in place and as it goes.
fn drawer(bench: Bench) !void {
    const application = bench.application;
    application.shell.screen = .statement;
    try bench.frame("statement");
    const shown = &application.screens.statement.drawer;
    for (application.book.?.ledger().transactions.all()) |transaction| {
        if (transaction.installments == 12) shown.shown = transaction.id;
    }
    shown.year = application.today.year;
    var label: [64]u8 = undefined;
    for (0..10) |step| {
        try bench.frame(try std.fmt.bufPrint(&label, "drawer in {d} ms", .{step * 32}));
        time += 32;
    }
    try bench.frame("drawer in place");
    shown.close();
    for (0..8) |step| {
        try bench.frame(try std.fmt.bufPrint(&label, "drawer out {d} ms", .{step * 32}));
        time += 32;
    }
}
