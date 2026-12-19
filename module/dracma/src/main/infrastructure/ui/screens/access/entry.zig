//! Entrar and Criar usuário, after the prototype: the window to themselves, a column in its middle with the logo and
//! the name, the warning while another `dracma` uses the database (and Tentar de novo), then the form. Creating a user
//! comes back to Entrar with its login typed.
const access = @import("domain/access/access.zig");
const gates = @import("infrastructure/ui/screens/access/gate.zig");
const Gate = gates.Gate;
const Here = gates.Here;
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const themes = @import("infrastructure/ui/toolkit/theme.zig");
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
    if (gate.busy) try busy(gate, here);
    if (gate.phase == .create_user) try creating(gate, here) else try signing(gate, here);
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
    try texts.label(ui, theme, .{ .name = "what" }, "Finanças pessoais", .{ .kind = .muted });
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
    try texts.label(ui, theme, .{ .name = "title" }, "Outro Dracma está usando este banco", .{ .kind = .strong, .width = .{ .grow = 1 } });
    const muted: texts.Options = .{ .kind = .muted, .width = .{ .grow = 1 } };
    try texts.label(ui, theme, .{ .name = "why" }, "No modo standalone só um Dracma usa o banco por vez.", muted);
    try texts.label(ui, theme, .{ .name = "how" }, "Feche o outro e tente de novo.", muted);
    const retry = try buttons.button(ui, theme, .{ .name = "retry" }, "Tentar de novo", .{});
    try ui.close();
    if (!retry) return;
    gate.busy = !gate.facade.claim();
    if (!gate.busy) here.tell("Banco liberado", .{});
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
    try texts.label(ui, theme, .{ .name = "title" }, "Entrar", .{ .kind = .heading });
    const login = try labeled(here, &forms.login, .{ .name = "login", .caption = "Usuário" });
    const password = try labeled(here, &forms.password, .{ .name = "password", .caption = "Senha", .secret = true });
    try refusal(here, gate.said.text());
    const enter = try buttons.button(ui, theme, .{ .name = "enter" }, "Entrar", .{ .kind = .primary, .width = .{ .grow = 1 } });
    _ = try ui.open(.{ .name = "other" }, .{ .axis = .row, .width = .{ .grow = 1 }, .justify = .center });
    const create = try buttons.link(ui, theme, .{ .name = "create" }, "Criar usuário");
    try ui.close();
    try ui.close();
    if (login.changed or password.changed) gate.said = .{};
    if (create) {
        gate.phase = .create_user;
        gate.said = .{};
        return;
    }
    if (gate.busy or !(enter or password.submitted or login.submitted)) return;
    switch (gate.facade.signIn(forms.login.slice(), forms.password.slice())) {
        .refused => |refused| gate.said.set(try here.said(refused)),
        .done => |user| {
            gate.login.set(user.login);
            gate.name.set(user.name);
            forms.forget();
            gate.choose();
            here.tell("Bem-vindo, {s}", .{access.firstName(user.name)});
            if (gate.facade.importLegacy()) here.tell("Dados do Dracma Java importados no livro {s}", .{access.legacy_ledger});
        },
    }
}

fn creating(gate: *Gate, here: Here) !void {
    const ui = here.ui;
    const theme = here.theme;
    const forms = &gate.forms;
    try begin(here, "create_user");
    _ = try ui.open(.{ .name = "head" }, .{ .width = .{ .grow = 1 }, .gap = ui.px(4) });
    try texts.label(ui, theme, .{ .name = "title" }, "Criar usuário", .{ .kind = .heading });
    try texts.label(ui, theme, .{ .name = "text" }, "Cada usuário só vê os livros de que é membro.", .{ .kind = .muted, .width = .{ .grow = 1 } });
    try ui.close();
    const hint = "Letras minúsculas, números e _, começando por letra.";
    var changed = (try labeled(here, &forms.new_login, .{ .name = "login", .caption = "Usuário", .hint = hint })).changed;
    changed = (try labeled(here, &forms.new_name, .{ .name = "name", .caption = "Nome" })).changed or changed;
    const password: Labeled = .{ .name = "password", .caption = "Senha", .hint = "Pelo menos 8 caracteres.", .secret = true };
    changed = (try labeled(here, &forms.new_password, password)).changed or changed;
    const repeat = try labeled(here, &forms.repeat, .{ .name = "repeat", .caption = "Repita a senha", .secret = true });
    try refusal(here, gate.said.text());
    _ = try ui.open(.{ .name = "actions" }, .{ .axis = .row, .width = .{ .grow = 1 }, .justify = .end, .cross = .center, .gap = ui.px(16) });
    const back = try buttons.link(ui, theme, .{ .name = "back" }, "Voltar");
    const create = try buttons.button(ui, theme, .{ .name = "create" }, "Criar usuário", .{ .kind = .primary });
    try ui.close();
    try ui.close();
    if (changed or repeat.changed) gate.said = .{};
    if (back) {
        gate.phase = .sign_in;
        gate.said = .{};
        return;
    }
    if (gate.busy or !(create or repeat.submitted)) return;
    try made(gate, here);
}

/// Creates the user; Entrar then has its login.
fn made(gate: *Gate, here: Here) !void {
    const forms = &gate.forms;
    const user: access.NewUser = .{
        .login = forms.new_login.slice(),
        .name = forms.new_name.slice(),
        .password = forms.new_password.slice(),
        .repeat = forms.repeat.slice(),
    };
    if (gate.facade.createUser(user)) |refused| return gate.said.set(try here.said(refused));
    try forms.login.set(user.login);
    here.tell("Usuário {s} criado", .{user.login});
    inline for (.{ "new_login", "new_name" }) |name| @field(forms, name).clear();
    forms.forget();
    forms.password.clear();
    gate.phase = .sign_in;
    gate.said = .{};
}
