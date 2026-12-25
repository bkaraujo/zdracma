// imports: 12
//! Escolher livro, after the prototype: a header with the logo, who is in and Sair; then the invitations to the user
//! (Recusar, Aceitar), its ledgers (a card each, that opens it) and Novo livro, whose owner the user is.
const std = @import("std");

const access = @import("domain/access/access.zig");
const messages = @import("domain/shared/messages.zig");
const Refusal = @import("domain/shared/refusal.zig").Refusal;
const entry = @import("infrastructure/ui/screens/access/entry.zig");
const gates = @import("infrastructure/ui/screens/access/gate.zig");
const Gate = gates.Gate;
const Here = gates.Here;
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const buttons = @import("infrastructure/ui/widgets/button.zig");
const texts = @import("infrastructure/ui/widgets/text.zig");

/// Cards of ledgers on a row.
const per_row = 3;

pub fn build(gate: *Gate, here: Here) !void {
    const ui = here.ui;
    const theme = here.theme;
    _ = try ui.open(.{ .name = "access" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 } });
    try ui.paint(.{ .fill = .{ .color = theme.palette.background } });
    if (try header(gate, here)) {
        try ui.close();
        return try gate.signOut(here);
    }
    const padding: uis.Insets = .all(ui.px(24));
    const outer: uis.Box = .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .cross = .center, .padding = padding };
    const main: uis.Box = .{ .width = .{ .grow = 1 }, .max = .{ ui.px(880), std.math.maxInt(i32) }, .gap = ui.px(20) };

    const scrollers = @import("infrastructure/ui/widgets/scroller.zig");
    try scrollers.begin(ui, .{ .name = "scroll" }, outer, main, &gate.offset);
    try texts.label(ui, theme, .{ .name = "title" }, messages.text("access.ui.choose.title"), .{ .kind = .heading });
    if (gate.lists.failed) try entry.refusal(here, try here.said(.rule("storage.unavailable")));
    const lists = gate.lists;
    if (lists.invitations.len > 0) try invitations(gate, here, lists.invitations);
    if (try ledgers(here, lists.ledgers)) |chosen| {
        try finish(ui);
        return gate.open(chosen, here);
    }
    try novel(gate, here);
    try finish(ui);
}

fn finish(ui: *uis.Ui) !void {
    try ui.close();
    try ui.close();
    try ui.close();
}

/// The logo and the name, who is in, and Sair; true when Sair was pressed.
fn header(gate: *const Gate, here: Here) !bool {
    const ui = here.ui;
    const theme = here.theme;
    const padding: uis.Insets = .symmetric(ui.px(24), ui.px(8));
    _ = try ui.open(.{ .name = "header" }, .{ .axis = .row, .width = .{ .grow = 1 }, .padding = padding, .cross = .center, .gap = ui.px(12) });
    ui.shape().min[1] = ui.px(56);
    const side: uis.Size = .{ .fixed = ui.px(28) };
    _ = try ui.leaf(.{ .name = "logo" }, .{ .width = side, .height = side });

    const images = @import("infrastructure/ui/gfx/images.zig");
    try ui.paint(.{ .image = images.logo });
    try texts.label(ui, theme, .{ .name = "name" }, "Dracma", .{ .kind = .strong });
    _ = try ui.leaf(.{ .name = "space" }, .{ .width = .{ .grow = 1 } });
    const who = try std.fmt.allocPrint(here.scratch, "{s} ({s})", .{ gate.name.text(), gate.login.text() });
    try texts.label(ui, theme, .{ .name = "who" }, who, .{ .kind = .muted });
    const out = try buttons.button(ui, theme, .{ .name = "sign_out" }, messages.text("access.ui.sign_out"), .{});
    try ui.close();
    const thin: uis.Size = .{ .fixed = @max(ui.px(1), 1) };
    _ = try ui.leaf(.{ .name = "rule" }, .{ .width = .{ .grow = 1 }, .height = thin });
    try ui.paint(.{ .fill = .{ .color = theme.palette.border } });
    return out;
}

/// Who invited the user to which ledger, as what; each answered here.
fn invitations(gate: *Gate, here: Here, list: []const access.Invitation) !void {
    const ui = here.ui;
    const theme = here.theme;

    const cards = @import("infrastructure/ui/widgets/card.zig");
    try cards.begin(ui, theme, .{ .name = "invitations" }, .{ .highlight = true });
    try texts.label(ui, theme, .{ .name = "title" }, messages.text("access.ui.invitation.title"), .{ .kind = .strong });
    var replied: ?struct { access.Invitation, bool } = null;
    for (list, 0..) |invitation, index| {
        _ = try ui.open(.{ .index = index }, .{ .axis = .row, .width = .{ .grow = 1 }, .cross = .center, .gap = ui.px(16) });
        const role = try std.ascii.allocLowerString(here.scratch, invitation.role.name());
        const text = try messages.fill(here.scratch, "access.ui.invitation.text", &.{
            .{ .name = "from", .value = .{ .text = invitation.from } },
            .{ .name = "ledger", .value = .{ .text = invitation.ledger } },
            .{ .name = "role", .value = .{ .text = role } },
        });
        try texts.label(ui, theme, .{ .name = "text" }, text, .{ .width = .{ .grow = 1 } });
        const decline = messages.text("access.ui.invitation.decline");
        const accept = messages.text("access.ui.invitation.accept");
        if (try buttons.button(ui, theme, .{ .name = "decline" }, decline, .{})) replied = .{ invitation, false };
        if (try buttons.button(ui, theme, .{ .name = "accept" }, accept, .{ .kind = .primary })) replied = .{ invitation, true };
        try ui.close();
    }
    try cards.end(ui);
    const answer = replied orelse return;
    try gate.ask(here, .{ .answer = .{ .invitation = answer[0].id, .ledger = answer[0].ledger, .accept = answer[1] } });
}

/// What answering an invitation answered.
pub fn answered(gate: *Gate, here: Here, ledger: []const u8, accept: bool, why: ?Refusal) !void {
    if (why) |found| return gate.refuse(here, &gate.said, found);
    gate.lists.stale = true;
    if (!accept) return here.told("access.ui.invitation.declined", &.{});
    try here.told("access.ui.invitation.accepted", &.{.{ .name = "ledger", .value = .{ .text = ledger } }});
}

/// The ledgers of the user, a card each; the one clicked.
fn ledgers(here: Here, list: []const access.Ledger) !?access.Ledger {
    const ui = here.ui;
    const theme = here.theme;
    _ = try ui.open(.{ .name = "ledgers" }, .{ .width = .{ .grow = 1 }, .gap = ui.px(10) });
    try texts.label(ui, theme, .{ .name = "title" }, messages.text("access.ui.choose.ledgers"), .{ .kind = .strong });
    const none = messages.text("access.ui.choose.none");
    if (list.len == 0) try texts.label(ui, theme, .{ .name = "none" }, none, .{ .kind = .muted });
    var chosen: ?access.Ledger = null;
    var start: usize = 0;
    while (start < list.len) : (start += per_row) {
        _ = try ui.open(.{ .index = start / per_row }, .{ .axis = .row, .width = .{ .grow = 1 }, .gap = ui.px(12) });
        for (start..start + per_row) |index| {
            if (index >= list.len) {
                _ = try ui.leaf(.{ .index = index }, .{ .width = .{ .grow = 1 } });
                continue;
            }
            if (try card(here, index, list[index])) chosen = list[index];
        }
        try ui.close();
    }
    try ui.close();
    return chosen;
}

/// A ledger: its name, the role of the user and how many members; true when clicked.
fn card(here: Here, index: usize, ledger: access.Ledger) !bool {
    const ui = here.ui;
    const theme = here.theme;
    _ = try ui.open(.{ .index = index }, .{ .width = .{ .grow = 1 }, .padding = .all(ui.px(16)), .gap = ui.px(8) });
    const state = try ui.interact(.{ .focusable = true });
    const radius = theme.radius +| 2;
    try ui.paint(.{ .fill = .{ .color = buttons.shade(theme, state, theme.palette.surface), .radius = radius } });
    try ui.paint(.{ .border = .{ .color = if (state.focused) theme.palette.focus else theme.palette.border, .radius = radius } });
    try texts.label(ui, theme, .{ .name = "name" }, ledger.name, .{ .kind = .strong, .width = .{ .grow = 1 } });
    _ = try ui.open(.{ .name = "facts" }, .{ .axis = .row, .cross = .center, .gap = ui.px(8) });

    const badges = @import("infrastructure/ui/widgets/badge.zig");
    try badges.badge(ui, theme, .{ .name = "role" }, ledger.role.name(), .accent);
    const one = messages.text("access.ui.choose.members.one");
    const count = if (ledger.members == 1) one else try messages.fill(here.scratch, "access.ui.choose.members.many", &.{
        .{ .name = "n", .value = .{ .plain = ledger.members } },
    });
    try texts.label(ui, theme, .{ .name = "members" }, count, .{ .kind = .muted });
    try ui.close();
    try texts.label(ui, theme, .{ .name = "open" }, messages.text("access.ui.choose.open"), .{ .kind = .strong, .color = theme.palette.accent });
    try ui.close();
    return buttons.activated(ui, state);
}

/// Novo livro: its name, and the user its owner.
fn novel(gate: *Gate, here: Here) !void {
    const ui = here.ui;
    const theme = here.theme;

    const cards = @import("infrastructure/ui/widgets/card.zig");
    try cards.begin(ui, theme, .{ .name = "new" }, .{});
    try texts.label(ui, theme, .{ .name = "title" }, messages.text("access.ui.ledger.new"), .{ .kind = .strong });
    try texts.label(ui, theme, .{ .name = "text" }, messages.text("access.ui.ledger.new.text"), .{ .kind = .muted });
    _ = try ui.open(.{ .name = "form" }, .{ .axis = .row, .width = .{ .grow = 1 }, .cross = .end, .gap = ui.px(12) });
    const typed = try entry.labeled(here, &gate.forms.ledger, .{ .name = "name", .caption = messages.text("access.ui.ledger.name") });
    const create = try buttons.button(ui, theme, .{ .name = "create" }, messages.text("access.ui.ledger.create"), .{ .kind = .primary });
    try ui.close();
    try entry.refusal(here, gate.said.text());
    try cards.end(ui);
    if (typed.changed) gate.said = .{};
    if (!(create or typed.submitted)) return;
    const name = access.trimmed(gate.forms.ledger.slice());
    try gate.ask(here, .{ .create_ledger = .{ .name = name } });
}

/// What creating a ledger answered.
pub fn created(gate: *Gate, here: Here, name: []const u8, why: ?Refusal) !void {
    if (why) |found| return gate.refuse(here, &gate.said, found);
    try here.told("access.ui.ledger.created", &.{.{ .name = "name", .value = .{ .text = name } }});
    gate.forms.ledger.clear();
    gate.said = .{};
    gate.lists.stale = true;
}
