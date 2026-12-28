//! Entrar and Criar usuário, after the prototype: the window to themselves, a column in its middle with the logo and
//! the name, then the form; the warning while another `dracma` uses the database or while the server cannot be reached
//! (each with Tentar de novo) floats at the top of the window, so the column does not move. Creating a user comes back
//! to Entrar with its login typed.
// imports: 13
const std = @import("std");

const facades = @import("application/ports/access_facade.zig");
const access = @import("domain/access/access.zig");
const messages = @import("domain/shared/messages.zig");
const Refusal = @import("domain/shared/refusal.zig").Refusal;
const gates = @import("infrastructure/ui/screens/access/gate.zig");
const Gate = gates.Gate;
const Here = gates.Here;
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const buttons = @import("infrastructure/ui/widgets/button.zig");
const editors = @import("infrastructure/ui/widgets/editor.zig");
const texts = @import("infrastructure/ui/widgets/text.zig");

pub fn build(gate: *Gate, here: Here) !void {
    const ui = here.ui;
    const theme = here.theme;
    _ = try ui.open(.{ .name = "access" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .justify = .center, .cross = .center });
    try ui.paint(.{ .fill = .{ .color = theme.palette.background } });
    const column: uis.Box = .{ .width = .{ .fixed = ui.px(400) }, .gap = ui.px(20) };
    _ = try ui.open(.{ .name = "column" }, column);
    try brand(ui, theme);
    ui.trapFocus(@tagName(gate.phase));
    if (gate.phase == .create_user) try creating(gate, here) else try signing(gate, here);
    try ui.close();
    if (gate.busy or gate.offline) try warnings(gate, here);
    try ui.close();
}

/// The warnings float at the top of the window, over it: the column of the forms stays where it was.
fn warnings(gate: *Gate, here: Here) !void {
    const ui = here.ui;
    const padding: uis.Insets = .all(ui.px(24));
    _ = try ui.open(.{ .name = "warnings" }, .{ .layer = true, .cross = .center, .padding = padding });
    _ = try ui.open(.{ .name = "column" }, .{ .width = .{ .fixed = ui.px(400) }, .gap = ui.px(20) });
    if (gate.busy) try busy(gate, here);
    if (gate.offline) try offline(gate, here);
    try ui.close();
    try ui.close();
}

/// The logo, the name and what it is.
fn brand(ui: *Ui, theme: *const themes.Theme) !void {
    _ = try ui.open(.{ .name = "brand" }, .{ .axis = .row, .cross = .center, .gap = ui.px(12) });
    const side: uis.Size = .{ .fixed = ui.px(40) };
    _ = try ui.leaf(.{ .name = "logo" }, .{ .width = side, .height = side });

    const images = @import("infrastructure/ui/gfx/images.zig");
    try ui.paint(.{ .image = images.logo });
    _ = try ui.open(.{ .name = "names" }, .{});
    try texts.label(ui, theme, .{ .name = "name" }, "Dracma", .{ .kind = .display });
    try texts.label(ui, theme, .{ .name = "what" }, messages.text("access.ui.tagline"), .{ .kind = .muted });
    try ui.close();
    try ui.close();
}

/// Another `dracma` holds the database: the forms wait for it to let go.
fn busy(gate: *Gate, here: Here) !void {
    const ui = here.ui;
    const theme = here.theme;
    const padding: uis.Insets = .all(ui.px(14));
    _ = try ui.open(.{ .name = "busy" }, .{ .width = .{ .grow = 1 }, .padding = padding, .gap = ui.px(theme.space.medium) });
    const radius = theme.radius +| 2;
    try ui.paint(.{ .fill = .{ .color = theme.palette.warning_tint, .radius = radius } });
    try ui.paint(.{ .border = .{ .color = theme.palette.warning, .radius = radius } });
    try texts.label(ui, theme, .{ .name = "title" }, messages.text("access.ui.busy.title"), .{ .kind = .strong, .width = .{ .grow = 1 } });
    const muted: texts.Options = .{ .kind = .muted, .width = .{ .grow = 1 } };
    try texts.label(ui, theme, .{ .name = "why" }, messages.text("access.ui.busy.why"), muted);
    try texts.label(ui, theme, .{ .name = "how" }, messages.text("access.ui.busy.how"), muted);
    const retry = try buttons.button(ui, theme, .{ .name = "retry" }, messages.text("access.ui.retry"), .{});
    try ui.close();
    if (!retry) return;
    try gate.ask(here, .{ .reach = .{ .notice = messages.text("access.ui.busy.over") } });
}

/// The server does not answer: the forms wait for it.
fn offline(gate: *Gate, here: Here) !void {
    const ui = here.ui;
    const theme = here.theme;
    const padding: uis.Insets = .all(ui.px(14));
    _ = try ui.open(.{ .name = "offline" }, .{ .width = .{ .grow = 1 }, .padding = padding, .gap = ui.px(theme.space.medium) });
    const radius = theme.radius +| 2;
    try ui.paint(.{ .fill = .{ .color = theme.palette.negative_tint, .radius = radius } });
    try ui.paint(.{ .border = .{ .color = theme.palette.negative, .radius = radius } });
    try texts.label(ui, theme, .{ .name = "title" }, messages.text("access.ui.offline.title"), .{ .kind = .strong, .width = .{ .grow = 1 } });
    // The prototype's sentence, a line at a time: a label does not wrap.
    const muted: texts.Options = .{ .kind = .muted, .width = .{ .grow = 1 } };
    try texts.label(ui, theme, .{ .name = "why" }, messages.text("access.ui.offline.why"), muted);
    try texts.label(ui, theme, .{ .name = "server" }, try std.fmt.allocPrint(here.scratch, "{s}.", .{gate.server}), muted);
    try texts.label(ui, theme, .{ .name = "how" }, messages.text("access.ui.offline.how"), muted);
    const retry = try buttons.button(ui, theme, .{ .name = "retry" }, messages.text("access.ui.retry"), .{});
    try ui.close();
    if (!retry) return;
    try gate.ask(here, .{ .reach = .{ .notice = messages.text("access.ui.offline.over") } });
}

/// What was refused, on the form; a server that cannot be reached shows its warning instead.
fn refused(gate: *Gate, here: Here, why: Refusal) !void {
    if (std.mem.eql(u8, why.key, "server.unreachable")) {
        gate.offline = true;
        gate.said = .{};
        return;
    }
    gate.said.set(try here.said(why));
}

/// A field under its name, and a hint under it (none when empty).
pub const Labeled = struct { name: []const u8, caption: []const u8, hint: []const u8 = "", secret: bool = false };

pub fn labeled(here: Here, editor: *editors.Editor, how: Labeled) !@import("infrastructure/ui/widgets/field.zig").Result {
    const ui = here.ui;
    const theme = here.theme;
    _ = try ui.open(.{ .name = how.name }, .{ .width = .{ .grow = 1 }, .gap = ui.px(6) });
    try texts.label(ui, theme, .{ .name = "caption" }, how.caption, .{ .kind = .caption, .width = .{ .grow = 1 } });

    const fields = @import("infrastructure/ui/widgets/field.zig");
    const result = try fields.field(ui, theme, .{ .name = "field" }, editor, .{ .secret = how.secret });
    if (how.hint.len > 0) try texts.label(ui, theme, .{ .name = "hint" }, how.hint, .{ .kind = .caption, .width = .{ .grow = 1 } });
    try ui.close();
    return result;
}

/// A field of CPF shows what was typed or pasted with the dots and the dash where they go (`access.typedCpf`); the caret
/// stays after the digits it was after.
pub fn typedCpf(editor: *editors.Editor) !void {
    const typed = access.typedCpf(editor.slice());
    if (std.mem.eql(u8, typed.text(), editor.slice())) return;
    var before: usize = 0;
    for (editor.slice()[0..editor.cursor]) |byte| before += @intFromBool(std.ascii.isDigit(byte));
    try editor.set(typed.text());
    var at: usize = 0;
    while (at < typed.text().len and before > 0) : (at += 1) before -= @intFromBool(std.ascii.isDigit(typed.text()[at]));
    editor.moveTo(at, false);
}

/// The line of what was refused, in the color of an error.
pub fn refusal(here: Here, text: []const u8) !void {
    const dialogs = @import("infrastructure/ui/widgets/dialog.zig");
    try dialogs.said(here.ui, here.theme, text);
}

/// A card of the window.
fn begin(here: Here, name: []const u8) !void {
    const ui = here.ui;
    const padding: uis.Insets = .all(ui.px(24));
    _ = try ui.open(.{ .name = name }, .{ .width = .{ .grow = 1 }, .padding = padding, .gap = ui.px(14) });
    const radius = here.theme.radius *| 2;
    try ui.paint(.{ .fill = .{ .color = here.theme.palette.surface, .radius = radius } });
    try ui.paint(.{ .border = .{ .color = here.theme.palette.border, .radius = radius } });
}

fn signing(gate: *Gate, here: Here) !void {
    const ui = here.ui;
    const theme = here.theme;
    const forms = &gate.forms;
    try begin(here, "sign_in");
    try texts.label(ui, theme, .{ .name = "title" }, messages.text("access.ui.enter"), .{ .kind = .heading });
    const login = try labeled(here, &forms.login, .{ .name = "login", .caption = messages.text("access.ui.cpf") });
    if (login.changed) try typedCpf(&forms.login);
    const password = try labeled(here, &forms.password, .{ .name = "password", .caption = messages.text("access.ui.password"), .secret = true });
    try refusal(here, gate.said.text());
    const enter = try buttons.button(ui, theme, .{ .name = "enter" }, messages.text("access.ui.enter"), .{
        .kind = .primary,
        .width = .{ .grow = 1 },
    });
    _ = try ui.open(.{ .name = "other" }, .{ .axis = .row, .width = .{ .grow = 1 }, .justify = .center });
    const create = try buttons.link(ui, theme, .{ .name = "create" }, messages.text("access.ui.user.create"));
    try ui.close();
    try ui.close();
    if (login.changed or password.changed) gate.said = .{};
    if (create and !gate.offline) {
        gate.phase = .create_user;
        gate.said = .{};
        return;
    }
    if (gate.stopped() or !(enter or password.submitted or login.submitted)) return;
    try gate.ask(here, .{ .sign_in = .{ .login = forms.login.slice(), .password = forms.password.slice() } });
}

/// What Entrar answered.
pub fn signed(gate: *Gate, here: Here, answer: facades.SignedIn) !void {
    switch (answer) {
        .refused => |why| try refused(gate, here, why),
        .done => |user| {
            gate.login.set(user.shown.text());
            gate.name.set(user.name);
            gate.admin = user.admin;
            gate.forms.forget();
            gate.choose();
            try here.told("access.ui.welcome", &.{.{ .name = "name", .value = .{ .text = access.firstName(user.name) } }});
            try gate.ask(here, .import_legacy);
        },
    }
}

fn creating(gate: *Gate, here: Here) !void {
    const ui = here.ui;
    const theme = here.theme;
    const forms = &gate.forms;
    try begin(here, "create_user");
    _ = try ui.open(.{ .name = "head" }, .{ .width = .{ .grow = 1 }, .gap = ui.px(4) });
    try texts.label(ui, theme, .{ .name = "title" }, messages.text("access.ui.user.create"), .{ .kind = .heading });
    try texts.label(ui, theme, .{ .name = "text" }, messages.text("access.ui.user.text"), .{ .kind = .muted, .width = .{ .grow = 1 } });
    try ui.close();
    const cpf: Labeled = .{ .name = "login", .caption = messages.text("access.ui.cpf"), .hint = messages.text("access.ui.user.cpf.hint") };
    var changed = (try labeled(here, &forms.new_login, cpf)).changed;
    if (changed) try typedCpf(&forms.new_login);
    if (gate.facade.code_required) {
        const code: Labeled = .{ .name = "code", .caption = messages.text("access.ui.user.code"), .hint = messages.text("access.ui.user.code.hint") };
        changed = (try labeled(here, &forms.new_code, code)).changed or changed;
    }
    changed = (try labeled(here, &forms.new_name, .{ .name = "name", .caption = messages.text("access.ui.user.name") })).changed or changed;
    const password: Labeled = .{
        .name = "password",
        .caption = messages.text("access.ui.password"),
        .hint = messages.text("access.ui.user.password.hint"),
        .secret = true,
    };
    changed = (try labeled(here, &forms.new_password, password)).changed or changed;
    const repeat = try labeled(here, &forms.repeat, .{ .name = "repeat", .caption = messages.text("access.ui.user.repeat"), .secret = true });
    try refusal(here, gate.said.text());
    _ = try ui.open(.{ .name = "actions" }, .{ .axis = .row, .width = .{ .grow = 1 }, .justify = .end, .cross = .center, .gap = ui.px(16) });
    const back = try buttons.link(ui, theme, .{ .name = "back" }, messages.text("ui.common.back"));
    const create = try buttons.button(ui, theme, .{ .name = "create" }, messages.text("access.ui.user.create"), .{ .kind = .primary });
    try ui.close();
    try ui.close();
    if (changed or repeat.changed) gate.said = .{};
    if (back) {
        gate.phase = .sign_in;
        gate.said = .{};
        return;
    }
    if (gate.stopped() or !(create or repeat.submitted)) return;
    try made(gate, here);
}

/// Creates the user.
fn made(gate: *Gate, here: Here) !void {
    const forms = &gate.forms;
    try gate.ask(here, .{ .create_user = .{
        .login = forms.new_login.slice(),
        .name = forms.new_name.slice(),
        .password = forms.new_password.slice(),
        .repeat = forms.repeat.slice(),
        .code = forms.new_code.slice(),
    } });
}

/// What creating the user answered: Entrar then has its CPF.
pub fn created(gate: *Gate, here: Here, login: []const u8, name: []const u8, why: ?Refusal) !void {
    const forms = &gate.forms;
    if (why) |found| return refused(gate, here, found);
    const typed = access.typedCpf(login);
    try forms.login.set(typed.text());
    try here.told("access.ui.user.created", &.{.{ .name = "name", .value = .{ .text = access.trimmed(name) } }});
    inline for (.{ "new_login", "new_code", "new_name" }) |field| @field(forms, field).clear();
    forms.forget();
    forms.password.clear();
    gate.phase = .sign_in;
    gate.said = .{};
}
