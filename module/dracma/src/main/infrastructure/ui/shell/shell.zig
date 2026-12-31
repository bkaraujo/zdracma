//! The screen's frame, after the prototype: the side menu (the logo and the name, the screens in groups that open and
//! close, the month closed, light, dark or the system's), the top bar (only the name of the screen, as in the menu, in
//! its middle) and the content: the screen's tools (period, search and its action) on a row at its top, then the
//! screen itself. Alt+Left and Alt+Right move the period; Alt+Up and Alt+Down go to the screen before or after in the
//! menu.
const std = @import("std");

const i18n = @import("commons/i18n.zig");
const date = @import("domain/shared.zig").date;
const messages = @import("domain/shared.zig").messages;
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const Theme = themes.Theme;
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const buttons = @import("infrastructure/ui/widgets/button.zig");
const editors = @import("infrastructure/ui/widgets/editor.zig");
const navs = @import("infrastructure/ui/widgets/nav.zig");
const texts = @import("infrastructure/ui/widgets/text.zig");

/// The screens of the app. The names also go to the log and are the keys of the menu's items.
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
    ledger,
    settings,
    admin,
};

/// The name of each screen, in the menu and in the top bar.
pub const titles = std.enums.EnumArray(Screen, []const u8).init(.{
    .home = messages.text("shell.screen.home"),
    .statement = messages.text("shell.screen.statement"),
    .installments = messages.text("shell.screen.installments"),
    .budget = messages.text("shell.screen.budget"),
    .projects = messages.text("shell.screen.projects"),
    .evolution = messages.text("shell.screen.evolution"),
    .net_worth = messages.text("shell.screen.net_worth"),
    .importing = messages.text("shell.screen.importing"),
    .chart = messages.text("shell.screen.chart"),
    .conflicts = messages.text("shell.screen.conflicts"),
    .ledger = messages.text("shell.screen.ledger"),
    .settings = messages.text("shell.screen.settings"),
    .admin = messages.text("shell.screen.admin"),
});

/// The groups of the menu, each opened alone: reports, records and entries.
pub const Group = enum { reports, records, entries };

/// The name at the head of each group of the menu.
pub const group_titles = std.enums.EnumArray(Group, []const u8).init(.{
    .reports = messages.text("shell.group.reports"),
    .records = messages.text("shell.group.records"),
    .entries = messages.text("shell.group.entries"),
});

/// The screens of each group, top to bottom; those in none are at the foot of the menu.
pub const groups = std.enums.EnumArray(Group, []const Screen).init(.{
    .reports = &.{ .home, .evolution, .net_worth },
    .records = &.{ .chart, .projects, .budget },
    .entries = &.{ .statement, .installments, .importing },
});

/// The screens of the menu, top to bottom, its groups open: what Alt+Up and Alt+Down go through.
pub const order = groups.get(.reports) ++ groups.get(.records) ++ groups.get(.entries);

/// The group of `screen`; null for one at the foot of the menu.
pub fn groupOf(screen: Screen) ?Group {
    for (std.enums.values(Group)) |group| {
        if (std.mem.indexOfScalar(Screen, groups.get(group), screen) != null) return group;
    }
    return null;
}

/// Light, dark, or as the system is (`Shell.system`): the scheme the user prefers.
pub const Choice = @import("domain/preferences/settings.zig").Scheme;

/// The rest of the screens, at the foot of the menu. With a session (the standalone mode), Livro e membros comes after
/// Conflitos; for an administrator, Administração after it. Configuração and Sair are icons beside the theme (`footer`).
const foot = [_]Screen{.conflicts};
const signed_foot = [_]Screen{ .conflicts, .ledger };

/// The side bar's part.
pub const side_id = uis.Id.root.child("shell").child("side");

/// What the menu asks of the session: Escolher livro (the brand), or Sair.
pub const Ask = enum { choose, sign_out };

/// The names of the months, January first. The foot of the menu shows their first three bytes.
pub const month_names = [_][]const u8{
    messages.text("format.month.1"),
    messages.text("format.month.2"),
    messages.text("format.month.3"),
    messages.text("format.month.4"),
    messages.text("format.month.5"),
    messages.text("format.month.6"),
    messages.text("format.month.7"),
    messages.text("format.month.8"),
    messages.text("format.month.9"),
    messages.text("format.month.10"),
    messages.text("format.month.11"),
    messages.text("format.month.12"),
};

/// The tools of the screen, at the top of the content: the period, by month or year, the search (a screen may keep
/// its own, as Projetos at its side) and the label of its action.
pub const Top = struct { period: Period = .month, search: bool = true, action: ?[]const u8 = null, tools: Tools = .none };

/// The buttons a screen has besides its action: Considerar planejados and Exportar of Evolução, Copiar realizado, Limpar
/// and Salvar of Orçamento.
pub const Tools = enum { none, evolution, budget };

/// The one of them pressed on this frame.
pub const Tool = enum { copy, clear, save, exporting };

/// What the period at the top of a screen steps by; `none`: the screen has no period.
pub const Period = enum { none, month, year };

/// The state of the frame around the screens: which one shows, its period and search, the menu and the theme.
pub const Shell = struct {
    screen: Screen = .home,
    period: date.YearMonth = .{ .year = 2000, .month = 1 },
    /// The theme chosen; `system` follows `system`, the system's when the app opened.
    choice: Choice = .system,
    system: themes.Scheme = .light,
    /// The group open in the menu, if any; when the screen changes, its own opens.
    opened: ?Group = .reports,
    shown: Screen = .home,
    search: editors.Editor,
    /// Considerar planejados, of Evolução.
    planned: bool = true,
    /// The tool of the screen pressed on this frame.
    tool: ?Tool = null,
    /// The ledger and the user of the session, as the brand shows them (`Livro Casa · Bruno`); null without one.
    signed: ?[]const u8 = null,
    /// What the menu asked of the session on this frame, for the app to do.
    asked: ?Ask = null,
    /// The user of the session may enter the administrator mode: Administração shows in the foot.
    admin: bool = false,
    /// The scale the side bar is described in (its font); the rest is in the UI's.
    side_scale: u16 = 120,

    pub fn init(gpa: std.mem.Allocator) Shell {
        return .{ .search = .init(gpa) };
    }

    pub fn deinit(self: *Shell) void {
        self.search.deinit();
    }

    /// The tools as when the app opens: nothing searched, the month `month`.
    pub fn renew(self: *Shell, month: date.YearMonth) void {
        self.search.clear();
        self.period = month;
    }

    /// The period `months` away; it stays where that would leave the years 1 to 9999.
    fn step(self: *Shell, months: i32) void {
        const last: date.YearMonth = date.monthOf(date.greatest);
        const left = date.until(self.period, last);
        const gone = date.until(.{ .year = 1, .month = 1 }, self.period);
        if (months <= left and -months <= gone) self.period = date.plus(self.period, months);
    }

    /// The scheme of the theme chosen.
    pub fn scheme(self: *const Shell) themes.Scheme {
        return switch (self.choice) {
            .light => .light,
            .dark => .dark,
            .system => self.system,
        };
    }

    /// Describes the menu and the top bar, then opens the content with the screen's tools. True when the screen's
    /// action was pressed.
    pub fn begin(self: *Shell, ui: *Ui, theme: *const Theme, top: Top, closed: ?date.YearMonth) !bool {
        self.shortcuts(ui, top.period);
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

    /// The brand at the top and the theme at the bottom stay in sight; the screens between them scroll in a low window.
    fn side(self: *Shell, ui: *Ui, theme: *const Theme, closed: ?date.YearMonth) !void {
        const scale = ui.scale;
        ui.scale = self.side_scale;
        defer ui.scale = scale;
        const padding = ui.px(12);
        const width: uis.Size = .{ .fixed = ui.px(theme.layout.sidebar) };
        const box: uis.Box = .{ .width = width, .height = .{ .grow = 1 }, .padding = .all(padding), .gap = ui.px(2) };
        _ = try ui.open(.{ .name = "side" }, box);
        try ui.paint(.{ .fill = .{ .color = theme.palette.side } });
        try self.brand(ui, theme);
        try navs.begin(ui, box.gap);
        try self.menu(ui, theme);
        _ = try ui.leaf(.{ .name = "space" }, .{ .height = .{ .grow = 1 } });
        if (self.signed == null) try self.items(ui, theme, "foot", &foot) else try self.signedFoot(ui, theme);
        try navs.end(ui);
        try self.footer(ui, theme, closed);
        try ui.close();
    }

    /// The logo and the name; with a session, the ledger and the user under it, the whole a link to Escolher livro.
    fn brand(self: *Shell, ui: *Ui, theme: *const Theme) !void {
        const brand_padding: uis.Insets = .{ .left = ui.px(12), .bottom = ui.px(theme.space.large) };
        const box: uis.Box = .{ .axis = .row, .width = .{ .grow = 1 }, .padding = brand_padding, .cross = .center, .gap = ui.px(10) };
        _ = try ui.open(.{ .name = "brand" }, box);
        const state = if (self.signed != null) try ui.interact(.{ .focusable = true }) else null;
        if (state) |found| {
            const clear: uis.Color = .{ .r = 0, .g = 0, .b = 0, .a = 0 };
            const fill = buttons.shade(theme, found, clear);
            if (fill.a > 0) try ui.paint(.{ .fill = .{ .color = fill, .radius = theme.radius } });
            if (found.focused) try ui.paint(.{ .border = .{ .color = theme.palette.focus, .width = buttons.ring(ui, 2), .radius = theme.radius } });
        }
        const logo: uis.Size = .{ .fixed = ui.px(28) };
        _ = try ui.leaf(.{ .name = "logo" }, .{ .width = logo, .height = logo });

        const images = @import("infrastructure/ui/gfx/images.zig");
        try ui.paint(.{ .image = images.logo });
        _ = try ui.open(.{ .name = "names" }, .{ .width = .{ .grow = 1 } });
        try texts.label(ui, theme, .{ .name = "name" }, "dracma", .{ .kind = .title });
        if (self.signed) |text| try texts.label(ui, theme, .{ .name = "signed" }, text, .{ .kind = .caption, .width = .{ .grow = 1 } });
        try ui.close();
        if (self.signed != null) {
            const square: uis.Size = .{ .fixed = ui.px(10) };
            _ = try ui.leaf(.{ .name = "change" }, .{ .width = square, .height = square });
            const width = buttons.ring(ui, 2);
            const color = theme.palette.muted;
            try ui.paint(.{ .segment = .{ .from = .{ 0.3, 0.1 }, .to = .{ 0.7, 0.5 }, .width = width, .color = color } });
            try ui.paint(.{ .segment = .{ .from = .{ 0.7, 0.5 }, .to = .{ 0.3, 0.9 }, .width = width, .color = color } });
        }
        try ui.close();
        if (state) |found| {
            if (buttons.activated(ui, found)) self.asked = .choose;
        }
    }

    /// The foot with a session: Livro e membros, then Administração for an administrator.
    fn signedFoot(self: *Shell, ui: *Ui, theme: *const Theme) !void {
        _ = try ui.open(.{ .name = "foot" }, .{ .width = .{ .grow = 1 }, .gap = ui.px(2) });
        for (signed_foot) |screen| {
            if (try navs.item(ui, theme, .{ .name = @tagName(screen) }, titles.get(screen), self.screen == screen)) self.screen = screen;
        }
        if (self.admin) {
            if (try navs.item(ui, theme, .{ .name = "admin" }, titles.get(.admin), self.screen == .admin)) self.screen = .admin;
        }
        try ui.close();
    }

    /// The groups, the one of the screen opened when it changes.
    fn menu(self: *Shell, ui: *Ui, theme: *const Theme) !void {
        if (self.shown != self.screen) {
            self.shown = self.screen;
            self.opened = groupOf(self.screen);
            // What was searched belongs to the screen left.
            self.search.clear();
        }
        _ = try ui.open(.{ .name = "menu" }, .{ .width = .{ .grow = 1 }, .gap = ui.px(2) });
        for (std.enums.values(Group)) |group| {
            _ = try ui.open(.{ .name = @tagName(group) }, .{ .width = .{ .grow = 1 }, .gap = ui.px(2) });
            const open = self.opened == group;
            const head: navs.Group = .{ .text = group_titles.get(group), .count = groups.get(group).len, .open = open };
            if (try navs.group(ui, theme, .{ .name = "head" }, head)) self.opened = if (open) null else group;
            if (open) try self.items(ui, theme, "items", groups.get(group));
            try ui.close();
        }
        try ui.close();
    }

    fn items(self: *Shell, ui: *Ui, theme: *const Theme, name: []const u8, screens: []const Screen) !void {
        _ = try ui.open(.{ .name = name }, .{ .width = .{ .grow = 1 }, .gap = ui.px(2) });
        for (screens) |screen| {
            if (try navs.item(ui, theme, .{ .name = @tagName(screen) }, titles.get(screen), self.screen == screen)) self.screen = screen;
        }
        try ui.close();
    }

    /// The month closed; then one row of icons: light, dark or the system's, and at its end Configuração and, with a
    /// session, Sair.
    fn footer(self: *Shell, ui: *Ui, theme: *const Theme, closed: ?date.YearMonth) !void {
        const padding: uis.Insets = .{ .left = ui.px(12), .top = ui.px(theme.space.medium) };
        _ = try ui.open(.{ .name = "footer" }, .{ .width = .{ .grow = 1 }, .padding = padding, .gap = ui.px(theme.space.medium) });
        try texts.label(ui, theme, .{ .name = "closed" }, try closedText(ui.scratch, closed), .{ .kind = .caption });
        _ = try ui.open(.{ .name = "scheme" }, .{ .axis = .row, .width = .{ .grow = 1 }, .gap = ui.px(theme.space.small) });

        const icons = @import("infrastructure/ui/gfx/icons.zig");
        // Each theme and its icon, in the order shown.
        const choices = [_]struct { Choice, icons.Icon }{ .{ .light, .sun }, .{ .dark, .moon }, .{ .system, .desktop } };
        for (choices) |item| {
            if (try navs.choice(ui, theme, .{ .name = @tagName(item[0]) }, item[1], self.choice == item[0])) self.choice = item[0];
        }
        _ = try ui.leaf(.{ .name = "space" }, .{ .width = .{ .grow = 1 } });
        if (try navs.choice(ui, theme, .{ .name = "settings" }, .gear, self.screen == .settings)) self.screen = .settings;
        if (self.signed != null) {
            if (try navs.choice(ui, theme, .{ .name = "sign_out" }, .@"right-from-bracket", false)) self.asked = .sign_out;
        }
        try ui.close();
        try ui.close();
    }

    /// The name of the screen, as in the menu, in its middle, and nothing else.
    fn bar(self: *Shell, ui: *Ui, theme: *const Theme) !void {
        const padding: uis.Insets = .symmetric(ui.px(theme.space.huge), ui.px(theme.space.medium));
        const box: uis.Box = .{ .axis = .row, .width = .{ .grow = 1 }, .padding = padding, .justify = .center, .cross = .center };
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

        const searches = @import("infrastructure/ui/widgets/search.zig");
        if (top.search) {
            _ = try ui.open(.{ .name = "find" }, .{ .width = .{ .grow = 1 }, .max = .{ ui.px(320), std.math.maxInt(i32) } });
            _ = try searches.search(ui, theme, .{ .name = "search" }, &self.search, messages.text("shell.search.placeholder"));
            try ui.close();
        }
        try self.extras(ui, theme, top.tools);
        const label = top.action orelse "";
        const acted = top.action != null and try buttons.button(ui, theme, .{ .name = "action" }, label, .{ .kind = .primary });
        try ui.close();
        return acted;
    }

    fn extras(self: *Shell, ui: *Ui, theme: *const Theme, shown: Tools) !void {
        self.tool = null;
        switch (shown) {
            .none => {},
            .evolution => {
                var on = self.planned;
                const label = messages.text("evolution.ui.planned");
                _ = try ui.open(.{ .name = "planned" }, .{ .axis = .row, .cross = .center, .gap = ui.px(theme.space.small) });
                if (try buttons.checkbox(ui, theme, .{ .name = "box" }, &on, label)) self.planned = on;
                try ui.close();
                try self.button(ui, theme, messages.text("web.common.export"), .exporting);
            },
            .budget => {
                const args = [_]@import("commons/i18n.zig").Arg{.{ .name = "year", .value = .{ .plain = self.period.year - 1 } }};
                try self.button(ui, theme, try messages.fill(ui.scratch, "budget.ui.copy.year", &args), .copy);
                try self.button(ui, theme, messages.text("budget.ui.clear"), .clear);
                try self.button(ui, theme, messages.text("ui.common.save"), .save);
            },
        }
    }

    fn button(self: *Shell, ui: *Ui, theme: *const Theme, label: []const u8, tool: Tool) !void {
        const kind: buttons.Kind = if (tool == .save) .primary else .secondary;
        if (try buttons.button(ui, theme, .{ .name = @tagName(tool) }, label, .{ .kind = kind })) self.tool = tool;
    }

    /// Alt and an arrow, not taken by a part of the screen: Left and Right move the period of a screen that has one;
    /// Up and Down go to the screen before or after in the menu (none past its ends, none from its foot). Nothing while
    /// something open over the screen has the keyboard.
    fn shortcuts(self: *Shell, ui: *Ui, period: Period) void {
        if (ui.holding.before) return;
        const inputs = @import("infrastructure/ui/toolkit/input.zig");
        const alt: inputs.Modifiers = .{ .alt = true };
        const months = stepOf(period);
        if (ui.input.take(.left, alt) and period != .none) self.step(-months);
        if (ui.input.take(.right, alt) and period != .none) self.step(months);
        const at = std.mem.indexOfScalar(Screen, order, self.screen) orelse return;
        if (ui.input.take(.up, alt) and at > 0) self.screen = order[at - 1];
        if (ui.input.take(.down, alt) and at + 1 < order.len) self.screen = order[at + 1];
    }

    fn periods(self: *Shell, ui: *Ui, theme: *const Theme, period: Period) !void {
        const months = stepOf(period);
        _ = try ui.open(.{ .name = "period" }, .{ .axis = .row, .cross = .center, .gap = ui.px(theme.space.small) });
        const square: uis.Size = .{ .fixed = ui.px(theme.row) };
        if (try buttons.button(ui, theme, .{ .name = "previous" }, "<", .{ .width = square })) self.step(-months);
        const text = try periodText(ui.scratch, self.period, period);
        try texts.label(ui, theme, .{ .name = "shown" }, text, .{ .width = .{ .fixed = ui.px(140) }, .alignment = .center });
        if (try buttons.button(ui, theme, .{ .name = "next" }, ">", .{ .width = square })) self.step(months);
        try ui.close();
    }
};

/// Months a step of the period moves.
fn stepOf(period: Period) i32 {
    return if (period == .year) 12 else 1;
}

pub fn periodText(a: std.mem.Allocator, month: date.YearMonth, period: Period) ![]const u8 {
    if (period == .year) return std.fmt.allocPrint(a, "{d}", .{month.year});
    const args = [_]i18n.Arg{
        .{ .name = "month", .value = .{ .text = month_names[month.month - 1] } },
        .{ .name = "year", .value = .{ .plain = month.year } },
    };
    return messages.fill(a, "shell.period.month", &args);
}

fn closedText(a: std.mem.Allocator, closed: ?date.YearMonth) ![]const u8 {
    const month = closed orelse return messages.text("shell.closed.none");
    const args = [_]i18n.Arg{
        .{ .name = "month", .value = .{ .text = month_names[month.month - 1][0..3] } },
        .{ .name = "year", .value = .{ .plain = month.year } },
    };
    return messages.fill(a, "shell.closed", &args);
}

/// A line of 1 pixel in the border's color: down a row, across a column.
fn line(ui: *Ui, theme: *const Theme, key: uis.Key, parent: uis.Axis) !void {
    const thin: uis.Size = .{ .fixed = @max(ui.px(1), 1) };
    const box: uis.Box = if (parent == .row) .{ .width = .{ .grow = 1 }, .height = thin } else .{ .width = thin, .height = .{ .grow = 1 } };
    _ = try ui.leaf(key, box);
    try ui.paint(.{ .fill = .{ .color = theme.palette.border } });
}
