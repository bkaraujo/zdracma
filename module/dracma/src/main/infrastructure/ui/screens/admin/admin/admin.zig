// file_length: 506
//! The functions of `screens/admin/admin`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const health = @import("application/admin.zig").health;
const messages = @import("domain/shared.zig").messages;
const gates = @import("infrastructure/ui/screens/access/gate.zig");
const Here = gates.Here;
const types = @import("infrastructure/ui/screens/admin/admin/types.zig");
const Administration = types.Administration;
const refresh_ms = types.refresh_ms;
const maintenances = @import("infrastructure/ui/screens/admin/maintenance.zig");
const uis = @import("infrastructure/ui/toolkit.zig").ui;
const buttons = @import("infrastructure/ui/widgets.zig").button;
const dropdowns = @import("infrastructure/ui/widgets.zig").dropdown;
const texts = @import("infrastructure/ui/widgets.zig").text;

/// The levels of the list of Avisos recentes.
const levels = [_]dropdowns.Option{
    .{ .text = messages.text("admin.ui.level.all") },
    .{ .text = messages.text("admin.ui.level.warning") },
    .{ .text = messages.text("admin.ui.level.failure") },
};

/// The most the content of the screen is wide, in logical pixels.
const wide = 1200;

/// The screen, in the shell's content.
pub fn build(self: *Administration, here: Here) !void {
    try prepare(self, here);
    const ui = here.ui;
    const scrollers = @import("infrastructure/ui/widgets.zig").scroller;
    const inner: uis.Box = .{ .width = .{ .grow = 1 }, .max = .{ ui.px(wide), std.math.maxInt(i32) }, .gap = ui.px(16) };
    try scrollers.begin(ui, .{ .name = "screen" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 } }, inner, &self.offset);
    if (self.phase == .on) try shown(self, here) else try locked(self, here);
    try scrollers.end(ui);
}

/// The state of the mode before the frame: asked on the first visit, ended when its time is up, read again when due (failed or not).
fn prepare(self: *Administration, here: Here) !void {
    try self.settle(here);
    try maintenances.settle(self, here);
    if (self.phase == .unknown) {
        self.phase = .asking;
        self.back = .locked;
        try self.ask(here, .state);
    }
    if (self.phase == .on and here.now >= self.until_ms) self.over();
    // A health measured before the recalculation ended does not have it: the one asked now does.
    if (self.maintenance.stale and !self.asking.waiting) {
        self.maintenance.stale = false;
        self.read_ms = here.now - refresh_ms;
    }
    const asked = self.asked;
    self.asked = false;
    if (self.phase != .on or !(asked or here.now - self.read_ms >= refresh_ms)) return;
    self.read_ms = here.now;
    try self.ask(here, .{ .report = .{ .asked = asked } });
}

/// In the mode: the warning, the tools, the cards, the requests and the warnings of the log.
fn shown(self: *Administration, here: Here) !void {
    try banner(self, here);
    const tab_bars = @import("infrastructure/ui/widgets.zig").tabs;
    if (try tab_bars.tabs(here.ui, here.theme, .{ .name = "tabs" }, &maintenances.tabs, &self.maintenance.tab)) self.offset = 0;
    if (self.maintenance.tab == 1) return maintenances.build(self, here);
    try tools(self, here);
    if (self.facade.code_fn != null) try @import("infrastructure/ui/screens/admin/signup.zig").build(self, here);
    if (self.facade.reload_pause_fn != null) try @import("infrastructure/ui/screens/admin/pause.zig").build(self, here);
    const report = self.report orelse return;
    try cards(here, report.cards);
    if (report.minutes.len > 0) try minutes(here, report.minutes);
    try notices(self, here, report.notices);
}

/// Modo administrador ativo até HH:MM, how long is left, and the way out.
fn banner(self: *Administration, here: Here) !void {
    const ui = here.ui;
    const theme = here.theme;
    const padding: uis.Insets = .symmetric(ui.px(14), ui.px(10));
    const box: uis.Box = .{ .axis = .row, .width = .{ .grow = 1 }, .padding = padding, .cross = .center, .gap = ui.px(12) };
    _ = try ui.open(.{ .name = "banner" }, box);
    const radius = theme.radius +| 2;
    try ui.paint(.{ .fill = .{ .color = theme.palette.warning_tint, .radius = radius } });
    try ui.paint(.{ .border = .{ .color = theme.palette.warning, .radius = radius } });
    try texts.label(ui, theme, .{ .name = "title" }, messages.text("admin.ui.mode.title"), .{ .kind = .strong });
    const left = try remaining(here.scratch, self.until_ms - here.now);
    const text = try messages.fill(here.scratch, "admin.ui.mode.until", &.{
        .{ .name = "until", .value = .{ .text = self.until.text() } },
        .{ .name = "left", .value = .{ .text = left } },
    });
    try texts.label(ui, theme, .{ .name = "until" }, text, .{ .width = .{ .grow = 1 } });
    const leave = try buttons.button(ui, theme, .{ .name = "leave" }, messages.text("admin.ui.mode.leave"), .{});
    try ui.close();
    if (!leave) return;

    const administration = @import("infrastructure/ui/screens/admin/admin/administration.zig");
    try administration.leave(self);
    self.phase = .locked;
    administration.forget(self);
    try here.told("admin.ui.mode.left", &.{});
}

/// `faltam 15 min`, the minutes begun counting whole; under a minute, `falta menos de 1 min`.
pub fn remaining(scratch: Allocator, ms: i64) ![]const u8 {
    if (ms < std.time.ms_per_min) return messages.text("admin.ui.left.under");
    const whole = @divTrunc(ms + std.time.ms_per_min - 1, std.time.ms_per_min);
    if (whole == 1) return messages.text("admin.ui.left.one");
    return messages.fill(scratch, "admin.ui.left.many", &.{.{ .name = "n", .value = .{ .number = whole } }});
}

/// Whose health it is, when it was read, and Atualizar.
fn tools(self: *Administration, here: Here) !void {
    const ui = here.ui;
    const theme = here.theme;
    _ = try ui.open(.{ .name = "tools" }, .{ .axis = .row, .width = .{ .grow = 1 }, .cross = .center, .gap = ui.px(16) });
    const source, const updated = if (self.report) |found| .{ found.source, found.updated } else .{ "", "--:--:--" };
    try texts.label(ui, theme, .{ .name = "source" }, source, .{ .kind = .muted, .width = .{ .grow = 1 } });
    const when = try messages.fill(here.scratch, "admin.ui.updated", &.{.{ .name = "time", .value = .{ .text = updated } }});
    try texts.label(ui, theme, .{ .name = "updated" }, when, .{ .kind = .muted, .yields = true });
    if (try buttons.button(ui, theme, .{ .name = "refresh" }, messages.text("admin.ui.refresh"), .{ .kind = .primary })) self.asked = true;
    try ui.close();
}

/// The cards, three to a row.
fn cards(here: Here, list: []const health.Card) !void {
    const ui = here.ui;
    const per_row = 3;
    var start: usize = 0;
    while (start < list.len) : (start += per_row) {
        _ = try ui.open(.{ .index = start }, .{ .axis = .row, .width = .{ .grow = 1 }, .gap = ui.px(16) });
        for (list[start..@min(start + per_row, list.len)], start..) |card, index| try cardOf(here, index, card);
        // A row that is not full keeps the width of the others' cards.
        for (@min(start + per_row, list.len)..start + per_row) |index| _ = try ui.leaf(.{ .index = index }, .{ .width = .{ .grow = 1 } });
        try ui.close();
    }
}

fn cardOf(here: Here, index: usize, card: health.Card) !void {
    const ui = here.ui;
    const theme = here.theme;
    const card_widgets = @import("infrastructure/ui/widgets.zig").card;
    try card_widgets.begin(ui, theme, .{ .index = index }, .{});
    try texts.label(ui, theme, .{ .name = "title" }, card.title, .{ .kind = .strong, .width = .{ .grow = 1 } });
    try texts.label(ui, theme, .{ .name = "note" }, card.note, .{ .kind = .caption, .width = .{ .grow = 1 } });
    for (card.lines, 0..) |line, at| {
        _ = try ui.open(.{ .index = at }, .{ .axis = .row, .width = .{ .grow = 1 }, .gap = ui.px(16) });
        try texts.label(ui, theme, .{ .name = "label" }, line.label, .{ .kind = .muted, .width = .{ .grow = 1 } });
        const needed = (try ui.measure(line.value, texts.styleOf(ui, theme, .strong)))[0];
        const first: uis.Size = .{ .upto = .{ .most = needed, .weight = 1000 } }; // what it needs, before the label
        try texts.label(ui, theme, .{ .name = "value" }, line.value, .{ .kind = .strong, .width = first, .color = colorOf(here, line.level) });
        try ui.close();
    }
    try card_widgets.end(ui);
}

fn colorOf(here: Here, level: health.Level) ?uis.Color {
    return switch (level) {
        .normal => null,
        .attention => here.theme.palette.warning,
        .problem => here.theme.palette.negative,
    };
}

/// Requisições por minuto: the last 5 minutes, the newest first.
fn minutes(here: Here, rows: []const health.Row) !void {
    const ui = here.ui;
    const why = messages.text("admin.ui.minutes.text");
    try section(here, "minutes", messages.text("admin.ui.minutes.title"), why);
    const minute = messages.text("admin.ui.minutes.minute");
    try head(here, &.{ minute, messages.text("admin.ui.minutes.requests"), "2xx", "4xx", "5xx", "p50", "p95", "p99" });
    var at = rows.len;
    while (at > 0) {
        at -= 1;
        const shown_row = rows[at];
        try row(here, at);
        try cell(here, "time", shown_row.time, .left, null);
        try cell(here, "total", shown_row.total, .right, null);
        try cell(here, "ok", shown_row.ok, .right, null);
        try cell(here, "client", shown_row.client, .right, null);
        try cell(here, "server", shown_row.server, .right, colorOf(here, shown_row.level));
        try cell(here, "p50", shown_row.p50, .right, null);
        try cell(here, "p95", shown_row.p95, .right, null);
        try cell(here, "p99", shown_row.p99, .right, null);
        try ui.close();
    }
    try ui.close();
}

/// Avisos recentes: the newest first, of the level chosen.
fn notices(self: *Administration, here: Here, list: []const health.Notice) !void {
    const ui = here.ui;
    const theme = here.theme;
    const why = messages.text("admin.ui.notices.text");
    try section(here, "notices", messages.text("admin.ui.notices.title"), why);
    _ = try ui.open(.{ .name = "level" }, .{ .width = .{ .fixed = ui.px(200) }, .gap = ui.px(6) });
    try texts.label(ui, theme, .{ .name = "caption" }, messages.text("admin.ui.level.title"), .{ .kind = .caption });
    _ = try dropdowns.field(ui, theme, .{ .name = "list" }, &self.level, .{
        .chosen = self.chosen,
        .options = &levels,
        .placeholder = messages.text("admin.ui.level.placeholder"),
    });
    try ui.close();
    var count: usize = 0;
    for (list) |notice| count += @intFromBool(matches(self.chosen, notice.level));
    if (count == 0) try texts.label(ui, theme, .{ .name = "none" }, messages.text("admin.ui.notices.none"), .{ .kind = .muted });
    if (count > 0) try head(here, &.{
        messages.text("admin.ui.notices.time"),   messages.text("admin.ui.level.title"),
        messages.text("admin.ui.notices.origin"), messages.text("admin.ui.notices.message"),
    });
    for (list, 0..) |notice, index| {
        if (!matches(self.chosen, notice.level)) continue;
        try row(here, index);
        try cell(here, "time", notice.time, .left, null);
        _ = try ui.open(.{ .name = "level" }, .{ .width = .{ .grow = 1 } });

        const badges = @import("infrastructure/ui/widgets.zig").badge;
        try badges.badge(ui, theme, .{ .name = "badge" }, notice.level.name(), if (notice.level == .warning) .warning else .negative);
        try ui.close();
        try cell(here, "origin", notice.origin, .left, theme.palette.muted);
        try cell(here, "text", notice.text, .left, null);
        try ui.close();
    }
    try ui.close();
}

/// Whether a notice of `level` shows with the level `chosen` of the list (Todos, Aviso, Erro).
pub fn matches(chosen: usize, level: health.NoticeLevel) bool {
    return switch (chosen) {
        1 => level == .warning,
        2 => level == .failure,
        else => true,
    };
}

/// A card with its title and what it is for; closed by the caller.
fn section(here: Here, name: []const u8, title: []const u8, text: []const u8) !void {
    const card_widgets = @import("infrastructure/ui/widgets.zig").card;
    try card_widgets.begin(here.ui, here.theme, .{ .name = name }, .{});
    try texts.label(here.ui, here.theme, .{ .name = "title" }, title, .{ .kind = .strong });
    try texts.label(here.ui, here.theme, .{ .name = "text" }, text, .{ .kind = .caption, .width = .{ .grow = 1 } });
}

fn head(here: Here, titles: []const []const u8) !void {
    const ui = here.ui;
    const padding: uis.Insets = .symmetric(ui.px(12), ui.px(8));
    _ = try ui.open(.{ .name = "head" }, .{ .axis = .row, .width = .{ .grow = 1 }, .padding = padding, .gap = ui.px(12) });
    try ui.paint(.{ .fill = .{ .color = here.theme.palette.stripe } });
    for (titles, 0..) |title, index| try texts.label(ui, here.theme, .{ .index = index }, title, .{ .kind = .tag, .width = .{ .grow = 1 } });
    try ui.close();
}

fn row(here: Here, index: usize) !void {
    const ui = here.ui;
    const padding: uis.Insets = .symmetric(ui.px(12), ui.px(4));
    _ = try ui.open(.{ .index = index }, .{ .axis = .row, .width = .{ .grow = 1 }, .padding = padding, .cross = .center, .gap = ui.px(12) });
    ui.shape().min[1] = ui.px(here.theme.row);
}

fn cell(here: Here, name: []const u8, text: []const u8, alignment: uis.TextAlign, color: ?uis.Color) !void {
    try texts.label(here.ui, here.theme, .{ .name = name }, text, .{ .width = .{ .grow = 1 }, .alignment = alignment, .color = color });
}

/// Out of the mode: why, and Confirmar senha.
fn locked(self: *Administration, here: Here) !void {
    const ui = here.ui;
    const theme = here.theme;
    const ended = self.phase == .expired;
    const card_widgets = @import("infrastructure/ui/widgets.zig").card;
    _ = try ui.open(.{ .name = "locked" }, .{ .width = .{ .grow = 1 }, .max = .{ ui.px(560), std.math.maxInt(i32) } });
    try card_widgets.begin(ui, theme, .{ .name = "card" }, .{});
    const over = try messages.fill(here.scratch, "admin.ui.expired.title", &.{.{ .name = "until", .value = .{ .text = self.until.text() } }});
    const title = if (ended) over else messages.text("admin.ui.locked.title");
    try texts.label(ui, theme, .{ .name = "title" }, title, .{ .kind = .strong, .width = .{ .grow = 1 } });
    const first = if (ended) messages.text("admin.ui.expired.first") else messages.text("admin.ui.locked.first");
    const second = if (ended) messages.text("admin.ui.expired.second") else messages.text("admin.ui.locked.second");
    try texts.label(ui, theme, .{ .name = "first" }, first, .{ .kind = .muted, .width = .{ .grow = 1 } });
    try texts.label(ui, theme, .{ .name = "second" }, second, .{ .kind = .muted, .width = .{ .grow = 1 } });
    const ask = try buttons.button(ui, theme, .{ .name = "ask" }, messages.text("admin.ui.locked.ask"), .{ .kind = .primary });
    try card_widgets.end(ui);
    try ui.close();
    if (!ask) return;
    self.back = self.phase;
    self.phase = .asking;
    self.password.clear();
    self.said = .{};
}

/// The list of levels and the dialog of the password, over the screen.
pub fn overlays(self: *Administration, here: Here, login: []const u8) !void {
    const offer: dropdowns.Offer = .{ .options = &levels, .none = messages.text("admin.ui.level.none") };
    if (try dropdowns.popup(here.ui, here.theme, .{ .name = "levels" }, &self.level, offer)) |picked| self.chosen = picked;
    try maintenances.overlay(self, here);
    if (self.phase != .asking) return;

    const passwords = @import("infrastructure/ui/screens/admin/password.zig");
    try passwords.build(self, here, login);
}
