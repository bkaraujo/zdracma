//! The methods of `GroupForm`.
const std = @import("std");

const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const types = @import("infrastructure/ui/screens/dialog/project_form/types.zig");
const GroupForm = types.GroupForm;
const themes = @import("infrastructure/ui/toolkit.zig").theme;
const Theme = themes.Theme;
const uis = @import("infrastructure/ui/toolkit.zig").ui;
const Ui = uis.Ui;

pub fn init(gpa: std.mem.Allocator) GroupForm {
    return .{ .name = .init(gpa) };
}

pub fn deinit(self: *GroupForm) void {
    self.name.deinit();
}

pub fn create(self: *GroupForm) !void {
    self.* = .{ .name = self.name, .open = true };
    try self.name.set("");
}

pub fn build(self: *GroupForm, ui: *Ui, theme: *const Theme, context: *Context) !bool {
    if (!self.open) return false;

    const messages = @import("domain/shared.zig").messages;
    const dialogs = @import("infrastructure/ui/widgets.zig").dialog;
    if (try dialogs.begin(ui, theme, .{ .name = "group" }, messages.text("projects.ui.group.new"), 440)) self.open = false;

    const texts = @import("infrastructure/ui/widgets.zig").text;
    try texts.label(ui, theme, .{ .name = "name_label" }, messages.text("projects.ui.name"), .{ .kind = .tag });

    const fields = @import("infrastructure/ui/widgets.zig").field;
    const typed = try fields.field(ui, theme, .{ .name = "name" }, &self.name, .{ .placeholder = messages.text("projects.ui.group.example") });

    const project_form = @import("infrastructure/ui/screens/dialog/project_form/project_form.zig");
    const saved = try project_form.foot(ui, theme, &self.said, &self.open);
    if (self.wait.take(context)) |answer| return project_form.settle(context, answer.refusal, &self.said, &self.open);
    if (!saved and !typed.submitted) return false;

    const ids = @import("domain/shared.zig").id;
    const actions = @import("infrastructure/ui/shell.zig").actions;
    const refused = try actions.saveGroup(context.book, context.scratch, ids.random(context.book.io), self.name.slice());
    if (self.wait.hold(context, refused)) return false;
    return project_form.settle(context, refused, &self.said, &self.open);
}
