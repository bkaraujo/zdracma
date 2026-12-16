// imports: 11
//! The screen's frame, after the prototype: the side menu (the screens, the month closed, light or dark), the top
//! bar (only the name of the screen, as in the menu) and the content: the screen's tools (period, search and its
//! action) on a row at its top, then the screen itself.
const std = @import("std");
const uis = @import("ui/ui.zig");
const themes = @import("ui/theme.zig");
const editors = @import("ui/widgets/editor.zig");
const texts = @import("ui/widgets/text.zig");
const buttons = @import("ui/widgets/button.zig");
const fields = @import("ui/widgets/field.zig");
const navs = @import("ui/widgets/nav.zig");
const date = @import("domain/date.zig");
const Ui = uis.Ui;
const Theme = themes.Theme;

pub const Screen = enum {
    home,
    statement,
    installments,
    budget,
    projects,
    evolution,
    net_worth,
    importing,
    chart,
    conflicts,
    settings,
    about,
    gallery,
};

pub const titles = std.enums.EnumArray(Screen, []const u8).init(.{
    .home = "Início",
    .statement = "Extrato",
    .installments = "Parcelamentos",
    .budget = "Orçamento",
    .projects = "Projetos",
    .evolution = "Evolução",
    .net_worth = "Patrimônio",
    .importing = "Importação",
    .chart = "Plano de contas",
    .conflicts = "Conflitos",
    .settings = "Configuração",
    .about = "Sobre",
    .gallery = "Componentes",
});

/// The menu, in the dracma's order; the rest goes at its foot.
const menu = [_]Screen{ .home, .statement, .installments, .budget, .projects, .evolution, .net_worth, .importing, .chart };
const foot = [_]Screen{ .conflicts, .settings, .about, .gallery };

pub const month_names = [_][]const u8{
    "janeiro",  "fevereiro",
    "março",
    "abril",    "maio",
    "junho",    "julho",
    "agosto",   "setembro",
    "outubro",  "novembro",
    "dezembro",
};

/// The tools of the screen, at the top of the content: the period, by month or year, the search (a screen may keep
/// its own, as Projetos at its side) and the label of its action.
pub const Top = struct { period: Period = .month, search: bool = true, action: ?[]const u8 = null };

pub const Period = enum { none, month, year };

pub const Shell = struct {
    screen: Screen = .home,
    period: date.YearMonth = .{ .year = 2000, .month = 1 },
    scheme: themes.Scheme = .light,
    search: editors.Editor,

    pub fn init(gpa: std.mem.Allocator) Shell {
        return .{ .search = .init(gpa) };
    }

    pub fn deinit(self: *Shell) void {
        self.search.deinit();
    }

    /// Describes the menu and the top bar, then opens the content with the screen's tools. True when the screen's
    /// action was pressed.
    pub fn begin(self: *Shell, ui: *Ui, theme: *const Theme, top: Top, closed: ?date.YearMonth) !bool {
        _ = try ui.open(.{ .name = "shell" }, .{ .axis = .row, .width = .{ .grow = 1 }, .height = .{ .grow = 1 } });
        try ui.paint(.{ .fill = .{ .color = theme.palette.background } });
        try self.side(ui, theme, closed);
        try line(ui, theme, .{ .name = "edge" }, .column);
        _ = try ui.open(.{ .name = "main" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 } });
        try self.bar(ui, theme);
        try line(ui, theme, .{ .name = "rule" }, .row);
        const padding: uis.Insets = .symmetric(ui.px(theme.space.huge), ui.px(20));
        const box: uis.Box = .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .padding = padding, .gap = ui.px(theme.space.large) };
        _ = try ui.open(.{ .name = "content" }, box);
        ui.clip();
        return self.tools(ui, theme, top);
    }

    pub fn end(ui: *Ui) !void {
        try ui.close();
        try ui.close();
        try ui.close();
    }

    fn side(self: *Shell, ui: *Ui, theme: *const Theme, closed: ?date.YearMonth) !void {
        const padding = ui.px(12);
        const width: uis.Size = .{ .fixed = ui.px(theme.layout.sidebar) };
        const box: uis.Box = .{ .width = width, .height = .{ .grow = 1 }, .padding = .all(padding), .gap = ui.px(2) };
        _ = try ui.open(.{ .name = "side" }, box);
        try ui.paint(.{ .fill = .{ .color = theme.palette.side } });
        const brand: uis.Insets = .{ .left = ui.px(12), .bottom = ui.px(theme.space.large) };
        _ = try ui.open(.{ .name = "brand" }, .{ .width = .{ .grow = 1 }, .padding = brand });
        try texts.label(ui, theme, .{ .name = "name" }, "dracma", .{ .kind = .title });
        try ui.close();
        try self.items(ui, theme, "menu", &menu);
        _ = try ui.leaf(.{ .name = "space" }, .{ .height = .{ .grow = 1 } });
        try self.items(ui, theme, "foot", &foot);
        try self.footer(ui, theme, closed);
        try ui.close();
    }

    fn items(self: *Shell, ui: *Ui, theme: *const Theme, name: []const u8, screens: []const Screen) !void {
        _ = try ui.open(.{ .name = name }, .{ .width = .{ .grow = 1 }, .gap = ui.px(2) });
        for (screens) |screen| {
            if (try navs.item(ui, theme, .{ .name = @tagName(screen) }, titles.get(screen), self.screen == screen)) self.screen = screen;
        }
        try ui.close();
    }

    /// The month closed, and light or dark.
    fn footer(self: *Shell, ui: *Ui, theme: *const Theme, closed: ?date.YearMonth) !void {
        const padding: uis.Insets = .{ .left = ui.px(12), .top = ui.px(theme.space.medium) };
        _ = try ui.open(.{ .name = "footer" }, .{ .width = .{ .grow = 1 }, .padding = padding, .gap = ui.px(theme.space.medium) });
        try texts.label(ui, theme, .{ .name = "closed" }, try closedText(ui.scratch, closed), .{ .kind = .caption });
        _ = try ui.open(.{ .name = "scheme" }, .{ .axis = .row, .gap = ui.px(theme.space.small) });
        for ([_]themes.Scheme{ .dark, .light }) |scheme| {
            const kind: buttons.Kind = if (self.scheme == scheme) .secondary else .quiet;
            const text = if (scheme == .dark) "Escuro" else "Claro";
            if (try buttons.button(ui, theme, .{ .name = @tagName(scheme) }, text, .{ .kind = kind })) self.scheme = scheme;
        }
        try ui.close();
        try ui.close();
    }

    /// The name of the screen, as in the menu, and nothing else.
    fn bar(self: *Shell, ui: *Ui, theme: *const Theme) !void {
        const padding: uis.Insets = .symmetric(ui.px(theme.space.huge), ui.px(theme.space.medium));
        const box: uis.Box = .{ .axis = .row, .width = .{ .grow = 1 }, .padding = padding, .cross = .center };
        _ = try ui.open(.{ .name = "bar" }, box);
        ui.shape().min[1] = ui.px(theme.layout.topbar);
        try texts.label(ui, theme, .{ .name = "title" }, titles.get(self.screen), .{ .kind = .title });
        try ui.close();
    }

    /// The period at the left; the search and the action at the right. None of them: no row.
    fn tools(self: *Shell, ui: *Ui, theme: *const Theme, top: Top) !bool {
        if (top.period == .none and !top.search and top.action == null) return false;
        _ = try ui.open(.{ .name = "tools" }, .{ .axis = .row, .width = .{ .grow = 1 }, .cross = .center, .gap = ui.px(12) });
        if (top.period != .none) try self.periods(ui, theme, top.period);
        _ = try ui.leaf(.{ .name = "space" }, .{ .width = .{ .grow = 1 } });
        if (top.search) {
            _ = try ui.open(.{ .name = "find" }, .{ .width = .{ .grow = 1 }, .max = .{ ui.px(320), std.math.maxInt(i32) } });
            _ = try fields.field(ui, theme, .{ .name = "search" }, &self.search, .{ .placeholder = "Buscar…" });
            try ui.close();
        }
        const label = top.action orelse "";
        const acted = top.action != null and try buttons.button(ui, theme, .{ .name = "action" }, label, .{ .kind = .primary });
        try ui.close();
        return acted;
    }

    fn periods(self: *Shell, ui: *Ui, theme: *const Theme, period: Period) !void {
        const step: i32 = if (period == .year) 12 else 1;
        _ = try ui.open(.{ .name = "period" }, .{ .axis = .row, .cross = .center, .gap = ui.px(theme.space.small) });
        const square: uis.Size = .{ .fixed = ui.px(theme.row) };
        if (try buttons.button(ui, theme, .{ .name = "previous" }, "<", .{ .width = square })) self.period = date.plus(self.period, -step);
        const text = try periodText(ui.scratch, self.period, period);
        try texts.label(ui, theme, .{ .name = "shown" }, text, .{ .width = .{ .fixed = ui.px(140) }, .alignment = .center });
        if (try buttons.button(ui, theme, .{ .name = "next" }, ">", .{ .width = square })) self.period = date.plus(self.period, step);
        try ui.close();
    }
};

pub fn periodText(a: std.mem.Allocator, month: date.YearMonth, period: Period) ![]const u8 {
    if (period == .year) return std.fmt.allocPrint(a, "{d}", .{month.year});
    return std.fmt.allocPrint(a, "{s} de {d}", .{ month_names[month.month - 1], month.year });
}

fn closedText(a: std.mem.Allocator, closed: ?date.YearMonth) ![]const u8 {
    const month = closed orelse return "Nenhum mês fechado";
    return std.fmt.allocPrint(a, "Fechada até {s}/{d}", .{ month_names[month.month - 1][0..3], month.year });
}

/// A line of 1 pixel in the border's color: down a row, across a column.
fn line(ui: *Ui, theme: *const Theme, key: uis.Key, parent: uis.Axis) !void {
    const thin: uis.Size = .{ .fixed = @max(ui.px(1), 1) };
    const box: uis.Box = if (parent == .row) .{ .width = .{ .grow = 1 }, .height = thin } else .{ .width = thin, .height = .{ .grow = 1 } };
    _ = try ui.leaf(key, box);
    try ui.paint(.{ .fill = .{ .color = theme.palette.border } });
}
