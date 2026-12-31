//! Pausa entre recargas of Administração (client mode): the seconds between two F5 of a session, for everyone, and
//! Salvar. The server checks and keeps it; what it refuses goes on a line that is always there.
const std = @import("std");
const Allocator = std.mem.Allocator;

const Here = @import("infrastructure/ui/screens/access/gate.zig").Here;
const Administration = @import("infrastructure/ui/screens/admin/admin.zig").Administration;
const requests = @import("infrastructure/ui/screens/admin/requests.zig");
const editors = @import("infrastructure/ui/widgets/editor.zig");
const toasts = @import("infrastructure/ui/widgets/toast.zig");

/// What the card keeps between frames: the seconds as typed and what was refused.
pub const Pause = struct {
    seconds: editors.Editor,
    said: toasts.Note = .{},
    /// The pause being kept.
    asking: requests.Asking,

    pub fn init(gpa: Allocator) Pause {
        return .{ .seconds = .init(gpa), .asking = .init(gpa) };
    }

    pub fn deinit(self: *Pause) void {
        self.asking.deinit();
        self.seconds.deinit();
    }

    /// The pause as the server has it.
    pub fn show(self: *Pause, seconds: u32) !void {
        var text: [10]u8 = undefined;
        try self.seconds.set(try std.fmt.bufPrint(&text, "{d}", .{seconds}));
        self.said = .{};
    }
};

pub fn build(self: *Administration, here: Here) !void {
    const ui = here.ui;
    const theme = here.theme;
    const pause = &self.pause;
    const card_widgets = @import("infrastructure/ui/widgets/card.zig");
    const texts = @import("infrastructure/ui/widgets/text.zig");
    const buttons = @import("infrastructure/ui/widgets/button.zig");
    const entry = @import("infrastructure/ui/screens/access/entry.zig");

    try card_widgets.begin(ui, theme, .{ .name = "pause" }, .{});

    const messages = @import("domain/shared.zig").messages;
    try texts.label(ui, theme, .{ .name = "title" }, messages.text("admin.ui.reload.title"), .{ .kind = .strong });
    const why = messages.text("admin.ui.reload.text");
    try texts.label(ui, theme, .{ .name = "text" }, why, .{ .kind = .caption, .width = .{ .grow = 1 } });
    _ = try ui.open(.{ .name = "form" }, .{ .axis = .row, .cross = .end, .gap = ui.px(12) });
    _ = try ui.open(.{ .name = "box" }, .{ .width = .{ .fixed = ui.px(240) } });
    const field = try entry.labeled(here, &pause.seconds, .{ .name = "seconds", .caption = messages.text("admin.ui.reload.seconds") });
    try ui.close();
    const save = try buttons.button(ui, theme, .{ .name = "save" }, messages.text("ui.common.save"), .{ .kind = .primary });
    try ui.close();
    if (field.changed) pause.said = .{};
    try entry.refusal(here, pause.said.text());
    try card_widgets.end(ui);
    const typed = pause.seconds.slice();
    if (save or field.submitted) try pause.asking.ask(self.lanes.write, self.facade, .{ .request = .{ .pause = .{ .seconds = typed } } });
    try settle(self, here);
}

/// Acts on the answer that landed, if one did.
fn settle(self: *Administration, here: Here) !void {
    const answer = self.pause.asking.take() orelse return;
    switch (answer.result.pause) {
        .done => |seconds| {
            try self.pause.show(seconds);
            try here.told("admin.ui.reload.saved", &.{.{ .name = "seconds", .value = .{ .number = seconds } }});
        },
        .refused => |why| {
            if (std.mem.eql(u8, why.key, "admin.sudo.required")) return self.over();
            if (!self.ended(why)) self.pause.said.set(try here.said(why));
        },
    }
}
