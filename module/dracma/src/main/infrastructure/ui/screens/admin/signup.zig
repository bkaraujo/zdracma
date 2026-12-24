//! Código de cadastro of Administração, after the prototype (client mode): the CPF of who is going to sign up and Gerar
//! código; the code shows once, under the line of what was refused, in a place that is always there.
const std = @import("std");
const Allocator = std.mem.Allocator;

const refusals = @import("domain/shared/refusal.zig");
const gates = @import("infrastructure/ui/screens/access/gate.zig");
const Here = gates.Here;
const Administration = @import("infrastructure/ui/screens/admin/admin.zig").Administration;
const facades = @import("infrastructure/ui/screens/facade/admin_facade.zig");
const lines = @import("infrastructure/ui/screens/form/preferences.zig");
const editors = @import("infrastructure/ui/widgets/editor.zig");

pub const Signup = struct {
    login: editors.Editor,
    said: lines.Line = .{},
    /// The code generated and for whom: kept on the screen until another, or until the mode ends.
    code: gates.Kept(16) = .{},
    note: gates.Kept(128) = .{},

    pub fn init(gpa: Allocator) Signup {
        return .{ .login = .init(gpa) };
    }

    pub fn deinit(self: *Signup) void {
        self.login.deinit();
    }

    pub fn clear(self: *Signup) void {
        self.login.clear();
        self.said = .{};
        self.code = .{};
        self.note = .{};
    }
};

pub fn build(self: *Administration, here: Here) !void {
    const ui = here.ui;
    const theme = here.theme;
    const signup = &self.signup;
    const card_widgets = @import("infrastructure/ui/widgets/card.zig");
    const texts = @import("infrastructure/ui/widgets/text.zig");
    const buttons = @import("infrastructure/ui/widgets/button.zig");
    const entry = @import("infrastructure/ui/screens/access/entry.zig");

    try card_widgets.begin(ui, theme, .{ .name = "signup" }, .{});
    try texts.label(ui, theme, .{ .name = "title" }, "Código de cadastro", .{ .kind = .strong });
    const why = "Sem o código ninguém cria usuário. Vale 24 horas, uma vez só, para o CPF informado. Gerar outro invalida o anterior.";
    try texts.label(ui, theme, .{ .name = "text" }, why, .{ .kind = .caption, .width = .{ .grow = 1 } });
    _ = try ui.open(.{ .name = "form" }, .{ .axis = .row, .cross = .end, .gap = ui.px(12) });
    _ = try ui.open(.{ .name = "cpf" }, .{ .width = .{ .fixed = ui.px(240) } });
    const field = try entry.labeled(here, &signup.login, .{ .name = "login", .caption = "CPF de quem vai se cadastrar" });
    try ui.close();
    const generate = try buttons.button(ui, theme, .{ .name = "generate" }, "Gerar código", .{ .kind = .primary });
    try ui.close();
    if (field.changed) {
        try entry.typedCpf(&signup.login);
        signup.said = .{};
    }
    try entry.refusal(here, signup.said.text());
    _ = try ui.open(.{ .name = "made" }, .{ .width = .{ .grow = 1 }, .gap = ui.px(2) });
    ui.shape().min[1] = ui.px(44);
    try texts.label(ui, theme, .{ .name = "code" }, signup.code.text(), .{ .kind = .display });
    try texts.label(ui, theme, .{ .name = "note" }, signup.note.text(), .{ .kind = .caption, .width = .{ .grow = 1 } });
    try ui.close();
    try card_widgets.end(ui);
    const login = signup.login.slice();
    if (generate or field.submitted) try self.coding.ask(self.lanes.write, self.facade, .{ .request = .{ .code = .{ .login = login } } });
    try settle(self, here);
}

/// Acts on the code that landed, if one did.
pub fn settle(self: *Administration, here: Here) !void {
    const answer = self.coding.take() orelse return;
    const signup = &self.signup;
    switch (answer.result.code) {
        .done => |made| {
            signup.code.set(made.code);
            const note = "Para o CPF {s}, vale até amanhã às {s}. Copie agora: não aparece de novo.";
            signup.note.set(try std.fmt.allocPrint(here.scratch, note, .{ made.login, made.until }));
            signup.login.clear();
            signup.said = .{};
            here.tell("Código de cadastro gerado", .{});
        },
        .refused => |refusal| {
            if (std.mem.eql(u8, refusal.key, "admin.sudo.required")) {
                self.phase = .expired;
                signup.clear();
                return;
            }
            if (self.ended(refusal)) return;
            signup.code = .{};
            signup.note = .{};
            signup.said.set(try here.said(refusal));
        },
    }
}
