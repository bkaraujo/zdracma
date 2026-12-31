// imports: 16
//! Livro e membros, after the prototype: the role of the user in the ledger open; its name (an owner or an editor
//! saves it); its members (the owner takes one out, any other member leaves); and, for the owner, Convidar (a CPF and
//! a role, from a list with a live filter), the invitations not answered yet (Cancelar convite) and Apagar livro, which
//! asks the name typed again. Taking out, leaving and removing are confirmed in a dialog.
const std = @import("std");
const Allocator = std.mem.Allocator;

const access = @import("domain/access/access.zig");
const Id = @import("domain/shared.zig").id.Id;
const Refusal = @import("domain/shared.zig").refusal.Refusal;
const messages = @import("domain/shared.zig").messages;
const entry = @import("infrastructure/ui/screens/access/entry.zig");
const gates = @import("infrastructure/ui/screens/access/gate.zig");
const Gate = gates.Gate;
const Here = gates.Here;
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const buttons = @import("infrastructure/ui/widgets/button.zig");
const dropdowns = @import("infrastructure/ui/widgets/dropdown.zig");
const editors = @import("infrastructure/ui/widgets/editor.zig");
const texts = @import("infrastructure/ui/widgets/text.zig");
const toasts = @import("infrastructure/ui/widgets/toast.zig");

/// The options of the role of an invitation, as the list shows them.
const roles = [_]dropdowns.Option{ .{ .text = access.invitable[0].name() }, .{ .text = access.invitable[1].name() } };

/// What the dialog asks to confirm: a member taken out, the user leaving, or the ledger removed.
/// Leaving carries the user of the session.
pub const Confirm = union(enum) { remove: struct { user: Id, name: gates.Kept(4 * access.name_max) }, leave: Id, delete };

/// What the screen keeps between frames: its fields, the dialog open and what was refused. `login` and `role` are of
/// Convidar; `typed` is the name typed again to remove the ledger.
pub const Membership = struct {
    name: editors.Editor,
    /// The name shown was taken from the ledger open; a new one takes it again.
    named: bool = false,
    login: editors.Editor,
    role: access.Role = .reader,
    list: dropdowns.Dropdown,
    typed: editors.Editor,
    confirm: ?Confirm = null,
    /// How far the screen is scrolled.
    offset: i32 = 0,
    said_name: toasts.Note = .{},
    said_invite: toasts.Note = .{},
    said_confirm: toasts.Note = .{},

    pub fn init(gpa: Allocator) Membership {
        return .{ .name = .init(gpa), .login = .init(gpa), .list = .init(gpa), .typed = .init(gpa) };
    }

    pub fn deinit(self: *Membership) void {
        self.typed.deinit();
        self.list.deinit();
        self.login.deinit();
        self.name.deinit();
    }

    /// As when the ledger opens.
    pub fn reset(self: *Membership) void {
        self.named = false;
        self.login.clear();
        self.role = .reader;
        self.list.reset();
        self.typed.clear();
        self.confirm = null;
        self.offset = 0;
        self.said_name = .{};
        self.said_invite = .{};
        self.said_confirm = .{};
    }
};

/// The most the content of the screen is wide, in logical pixels.
const wide = 880;

/// The screen, in the shell's content.
pub fn build(gate: *Gate, here: Here) !void {
    const ledger = if (gate.ledger) |*found| found else return;
    try gate.settle(here);
    try gate.refresh();
    const self = &gate.membership;
    if (!self.named) {
        try self.name.set(ledger.name.text());
        self.named = true;
    }
    const ui = here.ui;
    const scrollers = @import("infrastructure/ui/widgets/scroller.zig");
    const inner: uis.Box = .{ .width = .{ .grow = 1 }, .max = .{ ui.px(wide), std.math.maxInt(i32) }, .gap = ui.px(16) };
    try scrollers.begin(ui, .{ .name = "screen" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 } }, inner, &self.offset);
    try role(here, ledger.role);
    if (gate.lists.failed) try entry.refusal(here, try here.said(.rule("storage.unavailable")));
    try naming(gate, ledger, here);
    try membersOf(gate, ledger.*, here);
    if (ledger.role == .owner) {
        try inviting(gate, ledger.id, here);
        try removal(gate, here);
    }
    try scrollers.end(ui);
}

/// "Você é", the role, and what it may do.
fn role(here: Here, which: access.Role) !void {
    const ui = here.ui;
    const theme = here.theme;
    _ = try ui.open(.{ .name = "role" }, .{ .axis = .row, .cross = .center, .gap = ui.px(8) });
    try texts.label(ui, theme, .{ .name = "you" }, messages.text("members.role.you"), .{ .kind = .muted });

    const badges = @import("infrastructure/ui/widgets/badge.zig");
    try badges.badge(ui, theme, .{ .name = "badge" }, which.name(), .accent);
    const says = switch (which) {
        .owner => messages.text("members.role.owner"),
        .editor => messages.text("members.role.editor"),
        .reader => messages.text("members.role.reader"),
    };
    try texts.label(ui, theme, .{ .name = "says" }, says, .{ .kind = .muted });
    try ui.close();
}

/// A card with its title and what it is for.
fn section(here: Here, name: []const u8, title: []const u8, text: []const u8) !void {
    const cards = @import("infrastructure/ui/widgets/card.zig");
    try cards.begin(here.ui, here.theme, .{ .name = name }, .{});
    try texts.label(here.ui, here.theme, .{ .name = "title" }, title, .{ .kind = .strong });
    try texts.label(here.ui, here.theme, .{ .name = "text" }, text, .{ .kind = .muted, .width = .{ .grow = 1 } });
}

/// Livro: its name, saved by who writes.
fn naming(gate: *Gate, ledger: *gates.Opened, here: Here) !void {
    const ui = here.ui;
    const self = &gate.membership;
    try section(here, "ledger", messages.text("members.ledger.title"), messages.text("members.ledger.text"));
    _ = try ui.open(.{ .name = "form" }, .{ .axis = .row, .width = .{ .grow = 1 }, .cross = .end, .gap = ui.px(12) });
    const typed = try entry.labeled(here, &self.name, .{ .name = "name", .caption = messages.text("access.ui.ledger.name") });
    const writes = ledger.role.writes();
    const save = writes and try buttons.button(ui, here.theme, .{ .name = "save" }, messages.text("ui.common.save"), .{ .kind = .primary });
    try ui.close();
    try entry.refusal(here, self.said_name.text());
    try ui.close();
    if (typed.changed) self.said_name = .{};
    if (!writes) {
        if (typed.changed) try self.name.set(ledger.name.text());
        return;
    }
    if (!(save or typed.submitted)) return;
    const name = access.trimmed(self.name.slice());
    try gate.ask(here, .{ .rename = .{ .ledger = ledger.id, .name = name } });
}

/// What saving the name answered.
pub fn renamed(gate: *Gate, here: Here, id: Id, name: []const u8, why: ?Refusal) !void {
    if (why) |found| return gate.refuse(here, &gate.membership.said_name, found);
    if (gate.ledger) |*ledger| if (std.mem.eql(u8, &ledger.id, &id)) ledger.name.set(name);
    try here.told("members.ledger.saved", &.{});
}

/// Membros: a row each, with what the user may do to it.
fn membersOf(gate: *Gate, ledger: gates.Opened, here: Here) !void {
    const ui = here.ui;
    const theme = here.theme;
    const self = &gate.membership;
    const owner = ledger.role == .owner;
    try section(here, "members", messages.text("members.title"), messages.text("members.text"));
    try head(here, &.{
        messages.text("members.column.name"), messages.text("access.ui.cpf"),
        messages.text("members.column.role"), messages.text("members.column.actions"),
    });
    for (gate.lists.members, 0..) |member, index| {
        try row(here, index);
        const name = if (member.me) try messages.fill(here.scratch, "members.me", &.{
            .{ .name = "name", .value = .{ .text = member.name } },
        }) else member.name;
        try cell(here, "name", name);
        try cell(here, "login", member.login);
        // The user of the session has the role of the ledger open.
        const role_of = if (member.me) ledger.role else member.role;
        try cell(here, "role", role_of.name());
        _ = try ui.open(.{ .name = "actions" }, .{ .axis = .row, .width = .{ .grow = 1 }, .justify = .end });
        if (owner and !member.me and role_of != .owner) {
            if (try buttons.button(ui, theme, .{ .name = "remove" }, messages.text("members.remove"), .{ .dense = true })) {
                var kept: gates.Kept(4 * access.name_max) = .{};
                kept.set(member.name);
                self.confirm = .{ .remove = .{ .user = member.user, .name = kept } };
            }
        }
        if (member.me and role_of != .owner) {
            const leave = messages.text("members.leave");
            if (try buttons.button(ui, theme, .{ .name = "leave" }, leave, .{ .dense = true })) self.confirm = .{ .leave = member.user };
        }
        try ui.close();
        try ui.close();
    }
    try ui.close();
}

/// The titles of the columns of a table of the screen.
fn head(here: Here, titles: []const []const u8) !void {
    const ui = here.ui;
    const padding: uis.Insets = .symmetric(ui.px(12), ui.px(8));
    _ = try ui.open(.{ .name = "head" }, .{ .axis = .row, .width = .{ .grow = 1 }, .padding = padding, .gap = ui.px(12) });
    try ui.paint(.{ .fill = .{ .color = here.theme.palette.stripe } });
    for (titles, 0..) |title, index| {
        const alignment: uis.TextAlign = if (index + 1 == titles.len) .right else .left;
        try texts.label(ui, here.theme, .{ .index = index }, title, .{ .kind = .tag, .width = .{ .grow = 1 }, .alignment = alignment });
    }
    try ui.close();
}

fn row(here: Here, index: usize) !void {
    const ui = here.ui;
    const padding: uis.Insets = .symmetric(ui.px(12), ui.px(4));
    _ = try ui.open(.{ .index = index }, .{ .axis = .row, .width = .{ .grow = 1 }, .padding = padding, .cross = .center, .gap = ui.px(12) });
    ui.shape().min[1] = ui.px(here.theme.row);
}

fn cell(here: Here, name: []const u8, text: []const u8) !void {
    try texts.label(here.ui, here.theme, .{ .name = name }, text, .{ .width = .{ .grow = 1 } });
}

/// Convidar: a CPF and a role; then the invitations that wait for an answer.
fn inviting(gate: *Gate, ledger: Id, here: Here) !void {
    const ui = here.ui;
    const theme = here.theme;
    const self = &gate.membership;
    const why = messages.text("members.invite.text");
    try section(here, "invite", messages.text("members.invite"), why);
    _ = try ui.open(.{ .name = "form" }, .{ .axis = .row, .width = .{ .grow = 1 }, .cross = .end, .gap = ui.px(12) });
    const typed = try entry.labeled(here, &self.login, .{ .name = "login", .caption = messages.text("members.invite.cpf") });
    if (typed.changed) try entry.typedCpf(&self.login);
    _ = try ui.open(.{ .name = "role" }, .{ .width = .{ .fixed = ui.px(180) }, .gap = ui.px(6) });
    try texts.label(ui, theme, .{ .name = "caption" }, messages.text("members.column.role"), .{ .kind = .caption });
    const chosen = std.mem.indexOfScalar(access.Role, &access.invitable, self.role);
    _ = try dropdowns.field(ui, theme, .{ .name = "list" }, &self.list, .{
        .chosen = chosen,
        .options = &roles,
        .placeholder = messages.text("members.invite.role.placeholder"),
    });
    try ui.close();
    const send = try buttons.button(ui, theme, .{ .name = "send" }, messages.text("members.invite"), .{ .kind = .primary });
    try ui.close();
    try entry.refusal(here, self.said_invite.text());
    try pendingOf(gate, ledger, here);
    try ui.close();
    if (typed.changed) self.said_invite = .{};
    if (!(send or typed.submitted)) return;
    const login = access.trimmed(self.login.slice());
    try gate.ask(here, .{ .invite = .{ .ledger = ledger, .login = login, .role = self.role } });
}

/// What Convidar answered.
pub fn invited(gate: *Gate, here: Here, login: []const u8, why: ?Refusal) !void {
    const self = &gate.membership;
    if (why) |found| return gate.refuse(here, &self.said_invite, found);
    const masked = access.maskedCpf(login);
    try here.told("members.invite.sent", &.{.{ .name = "login", .value = .{ .text = masked.text() } }});
    self.login.clear();
    self.role = .reader;
    gate.lists.stale = true;
}

/// Convites pendentes: who, as what, since when; each can be taken back.
fn pendingOf(gate: *Gate, ledger: Id, here: Here) !void {
    const ui = here.ui;
    const list = gate.lists.pending;
    _ = try ui.open(.{ .name = "pending" }, .{ .width = .{ .grow = 1 }, .gap = ui.px(8) });
    try texts.label(ui, here.theme, .{ .name = "title" }, messages.text("members.pending.title"), .{ .kind = .strong });
    if (list.len == 0) try texts.label(ui, here.theme, .{ .name = "none" }, messages.text("members.pending.none"), .{ .kind = .muted });
    if (list.len > 0) try head(here, &.{
        messages.text("access.ui.cpf"),       messages.text("members.column.role"),
        messages.text("members.column.sent"), messages.text("members.column.actions"),
    });
    var taking: ?access.Pending = null;
    for (list, 0..) |pending, index| {
        try row(here, index);
        try cell(here, "login", pending.login);
        try cell(here, "role", pending.role.name());
        const sent = pending.sent;
        try cell(here, "sent", try std.fmt.allocPrint(here.scratch, "{d:0>2}/{d:0>2}/{d}", .{ sent.day, sent.month, sent.year }));
        _ = try ui.open(.{ .name = "actions" }, .{ .axis = .row, .width = .{ .grow = 1 }, .justify = .end });
        if (try buttons.button(ui, here.theme, .{ .name = "revoke" }, messages.text("members.pending.revoke"), .{ .dense = true })) taking = pending;
        try ui.close();
        try ui.close();
    }
    try ui.close();
    const taken = taking orelse return;
    try gate.ask(here, .{ .revoke = .{ .ledger = ledger, .invitation = taken.id, .login = taken.login } });
}

/// What taking an invitation back answered.
pub fn revoked(gate: *Gate, here: Here, login: []const u8, why: ?Refusal) !void {
    if (why) |found| return gate.refuse(here, &gate.membership.said_invite, found);
    try here.told("members.pending.revoked", &.{.{ .name = "login", .value = .{ .text = login } }});
    gate.lists.stale = true;
}

/// Apagar livro: the dialog asks the name.
fn removal(gate: *Gate, here: Here) !void {
    try section(here, "delete", messages.text("members.delete"), messages.text("members.delete.text"));
    const asked = try buttons.button(here.ui, here.theme, .{ .name = "ask" }, messages.text("members.delete.ask"), .{ .kind = .danger });
    try here.ui.close();
    if (!asked) return;
    gate.membership.typed.clear();
    gate.membership.confirm = .delete;
}

/// The list of the role and the dialog, over the screen.
pub fn overlays(gate: *Gate, here: Here) !void {
    const self = &gate.membership;
    const offer: dropdowns.Offer = .{ .options = &roles, .none = messages.text("members.invite.role.none") };
    if (try dropdowns.popup(here.ui, here.theme, .{ .name = "roles" }, &self.list, offer)) |picked| {
        self.role = access.invitable[picked];
        self.said_invite = .{};
    }
    const confirms = @import("infrastructure/ui/screens/access/confirm.zig");
    try confirms.build(gate, here);
}
