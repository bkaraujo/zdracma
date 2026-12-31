//! Código de cadastro of Administração, after the prototype (client mode): the CPF of who is going to sign up and Gerar
//! código; the code shows once, under the line of what was refused, in a place that is always there.
const std = @import("std");
const Allocator = std.mem.Allocator;

const facades = @import("application/ports/admin_facade.zig");
const messages = @import("domain/shared.zig").messages;
const refusals = @import("domain/shared.zig").refusal;
const gates = @import("infrastructure/ui/screens/access/gate.zig");
const Here = gates.Here;
const Administration = @import("infrastructure/ui/screens/admin/admin.zig").Administration;
const editors = @import("infrastructure/ui/widgets/editor.zig");
const toasts = @import("infrastructure/ui/widgets/toast.zig");

/// What the card keeps between frames: the CPF as typed, what was refused and the last code.
pub const Signup = struct {
    login: editors.Editor,
    said: toasts.Note = .{},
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
    try texts.label(ui, theme, .{ .name = "title" }, messages.text("admin.ui.signup.title"), .{ .kind = .strong });
    const why = messages.text("admin.ui.signup.text");
    try texts.label(ui, theme, .{ .name = "text" }, why, .{ .kind = .caption, .width = .{ .grow = 1 } });
    _ = try ui.open(.{ .name = "form" }, .{ .axis = .row, .cross = .end, .gap = ui.px(12) });
    _ = try ui.open(.{ .name = "cpf" }, .{ .width = .{ .fixed = ui.px(240) } });
    const field = try entry.labeled(here, &signup.login, .{ .name = "login", .caption = messages.text("admin.ui.signup.cpf") });
    try ui.close();
    const generate = try buttons.button(ui, theme, .{ .name = "generate" }, messages.text("admin.ui.signup.generate"), .{ .kind = .primary });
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
            signup.note.set(try messages.fill(here.scratch, "admin.ui.signup.note", &.{
                .{ .name = "login", .value = .{ .text = made.login } },
                .{ .name = "until", .value = .{ .text = made.until } },
            }));
            signup.login.clear();
            signup.said = .{};
            try here.told("admin.ui.signup.generated", &.{});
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
