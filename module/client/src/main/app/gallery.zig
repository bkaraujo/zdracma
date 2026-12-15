// imports: 12
//! The widgets on one screen, to see and try them in a real window until the app's screens exist (E3.7).
const std = @import("std");
const uis = @import("ui/ui.zig");
const themes = @import("ui/theme.zig");
const editors = @import("ui/widgets/editor.zig");
const texts = @import("ui/widgets/text.zig");
const buttons = @import("ui/widgets/button.zig");
const fields = @import("ui/widgets/field.zig");
const lists = @import("ui/widgets/list.zig");
const tables = @import("ui/widgets/table.zig");
const tab_bars = @import("ui/widgets/tabs.zig");
const dialogs = @import("ui/widgets/dialog.zig");
const moneys = @import("ui/widgets/money.zig");
const finances = @import("app/finances.zig");
const Ui = uis.Ui;

pub const rows = 1000;
const pages = [_][]const u8{ "Campos", "Lista", "Tabela", "Finanças" };
const columns = [_]tables.Column{
    .{ .title = "Data", .width = .{ .fixed = 96 } },
    .{ .title = "Descrição" },
    .{ .title = "Valor", .width = .{ .fixed = 120 }, .alignment = .right },
};

// fields: 11
pub const Gallery = struct {
    description: editors.Editor,
    reconciled: bool = false,
    page: usize = 0,
    list: lists.Scroll = .{},
    table: lists.Scroll = .{},
    chosen: ?usize = null,
    dialog: bool = false,
    /// What the user did last.
    said: []const u8 = "",
    saved: u32 = 0,
    finances: finances.Finances = .{},
    scheme: themes.Scheme = .light,

    pub fn init(gpa: std.mem.Allocator) Gallery {
        return .{ .description = .init(gpa) };
    }

    pub fn deinit(self: *Gallery) void {
        self.description.deinit();
    }

    pub fn build(self: *Gallery, ui: *Ui, theme: *const themes.Theme) !void {
        const space = ui.px(theme.space.large);
        _ = try ui.open(.{ .name = "screen" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .padding = .all(space), .gap = space });
        try ui.paint(.{ .fill = .{ .color = theme.palette.background } });
        _ = try ui.open(.{ .name = "top" }, .{ .axis = .row, .width = .{ .grow = 1 }, .cross = .center });
        try texts.label(ui, theme, .{ .name = "title" }, "dracma", .{ .kind = .heading, .width = .{ .grow = 1 } });
        const other = if (self.scheme == .light) "Tema escuro" else "Tema claro";
        if (try buttons.button(ui, theme, .{ .name = "scheme" }, other, .{ .kind = .quiet })) {
            self.scheme = if (self.scheme == .light) .dark else .light;
        }
        try ui.close();
        _ = try tab_bars.tabs(ui, theme, .{ .name = "tabs" }, &pages, &self.page);
        switch (self.page) {
            0 => try self.form(ui, theme),
            1 => try self.items(ui, theme),
            2 => try self.grid(ui, theme),
            else => try self.finances.build(ui, theme),
        }
        try ui.close();
        if (self.dialog) try self.confirm(ui, theme);
        try self.finances.calendar(ui, theme);
    }

    fn form(self: *Gallery, ui: *Ui, theme: *const themes.Theme) !void {
        const wide: [2]i32 = .{ ui.px(480), std.math.maxInt(i32) };
        _ = try ui.open(.{ .name = "form" }, .{ .width = .{ .grow = 1 }, .gap = ui.px(theme.space.medium), .max = wide });
        try texts.label(ui, theme, .{ .name = "label" }, "Descrição", .{ .kind = .caption });
        const typed = try fields.field(ui, theme, .{ .name = "description" }, &self.description, .{ .placeholder = "Ex.: mercado" });
        if (typed.submitted) self.said = "Enter no campo";
        if (try buttons.checkbox(ui, theme, .{ .name = "reconciled" }, &self.reconciled, "Conciliado")) self.said = "caixa marcada";
        _ = try ui.open(.{ .name = "actions" }, .{ .axis = .row, .gap = ui.px(theme.space.medium) });
        if (try buttons.button(ui, theme, .{ .name = "save" }, "Salvar", .{ .kind = .primary })) self.save();
        if (try buttons.button(ui, theme, .{ .name = "open" }, "Abrir diálogo", .{})) self.dialog = true;
        if (try buttons.button(ui, theme, .{ .name = "clear" }, "Limpar", .{ .kind = .quiet })) try self.description.set("");
        try ui.close();
        try texts.label(ui, theme, .{ .name = "said" }, self.said, .{ .kind = .muted });
        try ui.close();
    }

    fn save(self: *Gallery) void {
        self.saved += 1;
        self.said = "salvo";
    }

    fn items(self: *Gallery, ui: *Ui, theme: *const themes.Theme) !void {
        const range = try lists.begin(ui, theme, .{ .name = "list" }, &self.list, .{ .count = rows, .height = ui.px(theme.row) }, .{});
        for (range.first..range.end) |index| {
            var buffer: [32]u8 = undefined;
            const text = try ui.scratch.dupe(u8, try std.fmt.bufPrint(&buffer, "Item {d}", .{index + 1}));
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
        for (range.first..range.end) |index| {
            const state = try tables.row(ui, theme, index, self.chosen == index);
            if (state.clicked) self.chosen = index;
            var day: [16]u8 = undefined;
            var amount: moneys.Buffer = undefined;
            const date = try std.fmt.bufPrint(&day, "{d:0>2}/12/2026", .{index % 28 + 1});
            try tables.cell(ui, theme, &columns, 0, try ui.scratch.dupe(u8, date));
            try tables.cell(ui, theme, &columns, 1, "Lançamento de exemplo");
            const cents: i64 = @as(i64, @intCast(index * 7919 % 20000)) - 10000;
            const text = try ui.scratch.dupe(u8, moneys.format(&amount, cents));
            try tables.coloredCell(ui, theme, &columns, 2, text, if (cents < 0) theme.palette.negative else theme.palette.positive);
            try tables.endRow(ui);
        }
        try tables.end(ui);
    }

    fn confirm(self: *Gallery, ui: *Ui, theme: *const themes.Theme) !void {
        if (try dialogs.begin(ui, theme, .{ .name = "dialog" }, "Confirmar", 360)) self.dialog = false;
        try texts.label(ui, theme, .{ .name = "text" }, "Salvar o lançamento?", .{});
        try dialogs.actions(ui, theme);
        if (try buttons.button(ui, theme, .{ .name = "cancel" }, "Cancelar", .{})) self.dialog = false;
        if (try buttons.button(ui, theme, .{ .name = "ok" }, "Salvar", .{ .kind = .primary })) {
            self.save();
            self.dialog = false;
        }
        try ui.close();
        try dialogs.end(ui);
    }
};
