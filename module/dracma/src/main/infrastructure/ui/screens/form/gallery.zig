// imports: 13
//! Componentes: the widgets on one screen, to see and try them in a real window.
const std = @import("std");

const messages = @import("domain/shared/messages.zig");
const confirms = @import("infrastructure/ui/screens/dialog/gallery_confirm.zig");
const finances = @import("infrastructure/ui/screens/form/finances.zig");
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const editors = @import("infrastructure/ui/widgets/editor.zig");
const lists = @import("infrastructure/ui/widgets/list.zig");
const tables = @import("infrastructure/ui/widgets/table.zig");
const texts = @import("infrastructure/ui/widgets/text.zig");

pub const rows = 1000;
const pages = [_][]const u8{
    messages.text("gallery.tab.fields"),
    messages.text("gallery.tab.list"),
    messages.text("gallery.tab.table"),
    messages.text("gallery.tab.finances"),
};
const columns = [_]tables.Column{
    .{ .title = messages.text("widgets.column.date"), .width = .{ .fixed = 96 } },
    .{ .title = messages.text("widgets.column.description") },
    .{ .title = messages.text("widgets.column.value"), .width = .{ .fixed = 120 }, .alignment = .right },
};

pub const Gallery = struct {
    description: editors.Editor,
    reconciled: bool = false,
    page: usize = 0,
    list: lists.Scroll = .{},
    table: lists.Scroll = .{},
    chosen: ?usize = null,
    dialog: confirms.Confirm = .{},
    /// What the user did last.
    said: []const u8 = "",
    saved: u32 = 0,
    finances: finances.Finances = .{},

    pub fn init(gpa: std.mem.Allocator) Gallery {
        return .{ .description = .init(gpa) };
    }

    pub fn deinit(self: *Gallery) void {
        self.description.deinit();
    }

    pub fn build(self: *Gallery, ui: *Ui, theme: *const themes.Theme) !void {
        const space = ui.px(theme.space.large);
        _ = try ui.open(.{ .name = "screen" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = space });

        const tab_bars = @import("infrastructure/ui/widgets/tabs.zig");
        _ = try tab_bars.tabs(ui, theme, .{ .name = "tabs" }, &pages, &self.page);
        switch (self.page) {
            0 => try self.form(ui, theme),
            1 => try self.items(ui, theme),
            2 => try self.grid(ui, theme),
            else => try self.finances.build(ui, theme),
        }
        try ui.close();
    }

    /// The dialog and the calendar, over the whole window.
    pub fn overlays(self: *Gallery, ui: *Ui, theme: *const themes.Theme) !void {
        if (try self.dialog.build(ui, theme)) self.save();
        try self.finances.calendar(ui, theme);
    }

    fn form(self: *Gallery, ui: *Ui, theme: *const themes.Theme) !void {
        const wide: [2]i32 = .{ ui.px(480), std.math.maxInt(i32) };
        _ = try ui.open(.{ .name = "form" }, .{ .width = .{ .grow = 1 }, .gap = ui.px(theme.space.medium), .max = wide });
        try texts.label(ui, theme, .{ .name = "label" }, messages.text("widgets.column.description"), .{ .kind = .caption });

        const fields = @import("infrastructure/ui/widgets/field.zig");
        const hint = messages.text("gallery.description.placeholder");
        const typed = try fields.field(ui, theme, .{ .name = "description" }, &self.description, .{ .placeholder = hint });
        if (typed.submitted) self.said = messages.text("gallery.said.submitted");

        const buttons = @import("infrastructure/ui/widgets/button.zig");
        const reconciled = try buttons.checkbox(ui, theme, .{ .name = "reconciled" }, &self.reconciled, messages.text("gallery.reconciled"));
        if (reconciled) self.said = messages.text("gallery.said.checked");
        _ = try ui.open(.{ .name = "actions" }, .{ .axis = .row, .gap = ui.px(theme.space.medium) });
        if (try buttons.button(ui, theme, .{ .name = "save" }, messages.text("ui.common.save"), .{ .kind = .primary })) self.save();
        if (try buttons.button(ui, theme, .{ .name = "open" }, messages.text("gallery.dialog.open"), .{})) self.dialog.open = true;
        if (try buttons.button(ui, theme, .{ .name = "clear" }, messages.text("gallery.clear"), .{ .kind = .quiet })) try self.description.set("");
        try ui.close();
        try texts.label(ui, theme, .{ .name = "said" }, self.said, .{ .kind = .muted });
        try ui.close();
    }

    fn save(self: *Gallery) void {
        self.saved += 1;
        self.said = messages.text("gallery.said.saved");
    }

    fn items(self: *Gallery, ui: *Ui, theme: *const themes.Theme) !void {
        const range = try lists.begin(ui, theme, .{ .name = "list" }, &self.list, .{ .count = rows, .height = ui.px(theme.row) }, .{});
        for (range.first..range.end) |index| {
            const number: u32 = @intCast(index + 1);
            const text = try messages.fill(ui.scratch, "gallery.item", &.{.{ .name = "number", .value = .{ .plain = number } }});
            const padding: uis.Insets = .symmetric(ui.px(theme.space.medium), 0);
            const height: uis.Size = .{ .fixed = ui.px(theme.row) };
            _ = try ui.open(.{ .index = index }, .{ .width = .{ .grow = 1 }, .height = height, .padding = padding, .justify = .center });
            try texts.label(ui, theme, .{ .name = "text" }, text, .{});
            try ui.close();
        }
        try lists.end(ui);
    }

    fn grid(self: *Gallery, ui: *Ui, theme: *const themes.Theme) !void {
        const range = try tables.begin(ui, theme, .{ .name = "table" }, &columns, &self.table, rows);

        const moneys = @import("infrastructure/ui/widgets/money.zig");
        for (range.first..range.end) |index| {
            const state = try tables.row(ui, theme, index, self.chosen == index);
            if (state.clicked) self.chosen = index;
            var day: [16]u8 = undefined;
            var amount: moneys.Buffer = undefined;
            const date = try std.fmt.bufPrint(&day, "{d:0>2}/12/2026", .{index % 28 + 1});
            try tables.cell(ui, theme, &columns, 0, try ui.scratch.dupe(u8, date));
            try tables.cell(ui, theme, &columns, 1, messages.text("gallery.entry"));
            const cents: i64 = @as(i64, @intCast(index * 7919 % 20000)) - 10000;
            const text = try ui.scratch.dupe(u8, moneys.format(&amount, cents));
            try tables.coloredCell(ui, theme, &columns, 2, text, if (cents < 0) theme.palette.negative else theme.palette.positive);
            try tables.endRow(ui);
        }
        try tables.end(ui);
    }
};
