// imports: 20
// file_length: 506
//! Administração, after the prototype: the health of the server (or of this computer, in the standalone mode), for an
//! administrator in the administrator mode, a kind of sudo. Opening it asks the password again (Confirme sua senha);
//! the mode then lasts its time, never renewed by use, with a warning at the top and Sair do modo administrador. The
//! screen shows what the facade answers, ready: cards of lines, the requests by minute (server only) and the recent
//! warnings, filtered by level from a list with a live filter. It reads the health again every 5 s, and on Atualizar.
//! Out of the mode, a card says why and offers Confirmar senha. All that is the tab Saúde; the other is Manutenção
//! (`maintenance.zig`).
const std = @import("std");
const Allocator = std.mem.Allocator;

const health = @import("application/admin.zig").health;
const facades = @import("application/ports/admin_facade.zig");
const Refusal = @import("domain/shared.zig").refusal.Refusal;
const messages = @import("domain/shared.zig").messages;
const gates = @import("infrastructure/ui/screens/access/gate.zig");
const Here = gates.Here;
const maintenances = @import("infrastructure/ui/screens/admin/maintenance.zig");
const requests = @import("infrastructure/ui/screens/admin/requests.zig");
const runners = @import("infrastructure/ui/shell/runner.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const buttons = @import("infrastructure/ui/widgets/button.zig");
const dropdowns = @import("infrastructure/ui/widgets/dropdown.zig");
const editors = @import("infrastructure/ui/widgets/editor.zig");
const texts = @import("infrastructure/ui/widgets/text.zig");
const toasts = @import("infrastructure/ui/widgets/toast.zig");

/// How often the health is read again while the screen shows it.
pub const refresh_ms = 5_000;

/// Where the screen is: not asked yet, out of the mode, asking the password, in the mode, or after it ended.
pub const Phase = enum { unknown, locked, asking, on, expired };

/// The levels of the list of Avisos recentes.
const levels = [_]dropdowns.Option{
    .{ .text = messages.text("admin.ui.level.all") },
    .{ .text = messages.text("admin.ui.level.warning") },
    .{ .text = messages.text("admin.ui.level.failure") },
};

// fields: 25
pub const Administration = struct {
    facade: facades.AdminFacade,
    lanes: requests.Lanes = .{},
    /// The one thing asked for at a time, and the mode being left.
    asking: requests.Asking,
    leaving: requests.Asking,
    /// The code of Criar usuário being made, apart from `asking`: the health reads on while it is.
    coding: requests.Asking,
    phase: Phase = .unknown,
    /// Where Cancelar of the dialog goes back to.
    back: Phase = .locked,
    /// Whose health it is, as the dialog says it: the server, or this computer (standalone).
    target: []const u8 = messages.text("admin.ui.sudo.target"),
    /// The time of the frame when the mode ends.
    until_ms: i64 = 0,
    /// When it ends, `HH:MM`, as the facade tells it.
    until: gates.Kept(8) = .{},
    /// How long an entry lasts.
    lasts_ms: u64 = 0,
    password: editors.Editor,
    said: toasts.Note = .{},
    /// What could not be read.
    failed: toasts.Note = .{},
    /// The session ended on the server: the app goes back to Entrar.
    expired: bool = false,
    /// Atualizar was pressed: the health is read at the start of the next pass, as the texts of this one are of the last.
    asked: bool = false,
    /// The report shown, in an arena of its own; read again every `refresh_ms`.
    arena: std.heap.ArenaAllocator,
    report: ?health.Report = null,
    read_ms: i64 = 0,
    level: dropdowns.Dropdown,
    /// The level shown: an index of `levels`.
    chosen: usize = 0,
    offset: i32 = 0,
    signup: @import("infrastructure/ui/screens/admin/signup.zig").Signup,
    pause: @import("infrastructure/ui/screens/admin/pause.zig").Pause,
    maintenance: maintenances.Maintenance,

    pub fn init(gpa: Allocator, facade: facades.AdminFacade) Administration {
        return .{
            .facade = facade,
            .asking = .init(gpa),
            .leaving = .init(gpa),
            .coding = .init(gpa),
            .password = .init(gpa),
            .arena = .init(gpa),
            .level = .init(gpa),
            .signup = .init(gpa),
            .pause = .init(gpa),
            .maintenance = .init(gpa),
        };
    }

    pub fn deinit(self: *Administration) void {
        self.asking.deinit();
        self.leaving.deinit();
        self.coding.deinit();
        self.level.deinit();
        self.signup.deinit();
        self.pause.deinit();
        self.maintenance.deinit();
        self.arena.deinit();
        self.password.deinit();
    }

    /// The session ended, and the mode with it, where it is kept too: the next session asks the password again.
    pub fn reset(self: *Administration) !void {
        self.expired = false;
        self.asked = false;
        if (self.phase == .unknown) return;
        try self.leave();
        self.phase = .unknown;
        self.until_ms = 0;
        self.password.clear();
        self.signup.clear();
        self.said = .{};
        self.failed = .{};
        self.forget();
        self.chosen = 0;
        self.offset = 0;
        self.maintenance.clear();
    }

    /// When the screen wants its next frame: the next reading, or the end of the mode.
    pub fn wake(self: *const Administration, now: i64) ?i64 {
        if (self.phase != .on) return null;
        return @max(@min(self.read_ms + refresh_ms, self.until_ms), now);
    }

    fn forget(self: *Administration) void {
        if (self.phase != .on) {
            self.signup.clear();
            self.maintenance.confirming = false;
        }
        self.report = null;
        _ = self.arena.reset(.retain_capacity);
    }

    /// The mode ended: what was shown in it goes.
    pub fn over(self: *Administration) void {
        self.phase = .expired;
        self.forget();
    }

    /// The mode as the facade tells it.
    pub fn kept(self: *Administration, sudo: facades.Sudo, now: i64) !void {
        self.lasts_ms = sudo.lasts_ms;
        try self.pause.show(sudo.reload_pause_s);
        if (sudo.remaining_ms <= 0) return;
        self.phase = .on;
        self.until_ms = now + sudo.remaining_ms;
        self.until.set(sudo.until);
        self.read_ms = now - refresh_ms;
    }

    /// Leaves the mode where it is kept; what was being asked no longer matters.
    fn leave(self: *Administration) !void {
        self.asking.drop();
        self.coding.drop();
        self.pause.asking.drop();
        self.leaving.drop();
        try self.leaving.ask(self.lanes.write, self.facade, .{ .request = .leave });
    }

    /// Asks the facade, and acts on the answer: at once, or when it lands. Nothing while another is on its way.
    pub fn ask(self: *Administration, here: Here, request: requests.Request) !void {
        if (self.asking.waiting) return;
        const side = self.lanes.of(request, self.facade);
        try self.asking.ask(side.runner, side.facade, .{ .request = request });
        try self.settle(here);
    }

    /// Acts on the answer that landed, if one did.
    // unwraps: 1
    pub fn settle(self: *Administration, here: Here) !void {
        const answer = self.asking.take() orelse return;

        const copies = @import("infrastructure/ui/shell/copy.zig");
        switch (answer.args.request) {
            .state => switch (answer.result.sudo) {
                .done => |sudo| try self.kept(sudo, here.now),
                .refused => |why| if (!self.ended(why)) self.said.set(try here.said(why)),
            },
            .enter => switch (answer.result.sudo) {
                .refused => |why| if (!self.ended(why)) self.said.set(try here.said(why)),
                .done => |sudo| {
                    self.said = .{};
                    self.phase = .locked;
                    try self.kept(sudo, here.now);
                    if (self.phase == .on) try here.told("admin.ui.mode.entered", &.{.{ .name = "until", .value = .{ .text = self.until.text() } }});
                },
            },
            // The health; out of the mode, the screen says it ended.
            .report => |sent| {
                self.forget();
                switch (answer.result.report) {
                    .done => |found| {
                        self.report = try copies.deep(self.arena.allocator(), found);
                        self.failed = .{};
                        if (sent.asked) try here.told("admin.ui.health.updated", &.{});
                    },
                    .refused => |why| try self.refused(here, why),
                }
            },
            // Asked by `leaving`, whose answer is not taken; the code, by `coding`; the pause, by its card; the totals, by
            // `maintenance`.
            .leave, .code, .pause, .recount => unreachable,
        }
    }

    /// Whether `why` is the end of the session.
    pub fn ended(self: *Administration, why: Refusal) bool {
        if (!std.mem.eql(u8, why.key, gates.expired_key)) return false;
        self.expired = true;
        return true;
    }

    fn refused(self: *Administration, here: Here, why: Refusal) !void {
        if (std.mem.eql(u8, why.key, "admin.sudo.required")) return self.over();
        if (self.ended(why)) return;
        // A notice over the window, once until the refusal changes: the health reads again every few seconds.
        const text = try here.said(why);
        if (!std.mem.eql(u8, text, self.failed.text())) here.tell("{s}", .{text});
        self.failed.set(text);
    }
};

/// The most the content of the screen is wide, in logical pixels.
const wide = 1200;

/// The screen, in the shell's content.
pub fn build(self: *Administration, here: Here) !void {
    try prepare(self, here);
    const ui = here.ui;
    const scrollers = @import("infrastructure/ui/widgets/scroller.zig");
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
    const tab_bars = @import("infrastructure/ui/widgets/tabs.zig");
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
    try self.leave();
    self.phase = .locked;
    self.forget();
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
    const card_widgets = @import("infrastructure/ui/widgets/card.zig");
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

        const badges = @import("infrastructure/ui/widgets/badge.zig");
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
    const card_widgets = @import("infrastructure/ui/widgets/card.zig");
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
    const card_widgets = @import("infrastructure/ui/widgets/card.zig");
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
