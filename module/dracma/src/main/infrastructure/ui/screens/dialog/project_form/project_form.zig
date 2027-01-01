//! The functions of `screens/dialog/project_form`; the types name the ones that are their methods.
const std = @import("std");

const stores = @import("domain/ledger.zig").projects;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const messages = @import("domain/shared.zig").messages;
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const types = @import("infrastructure/ui/screens/dialog/project_form/types.zig");
const ProjectForm = types.ProjectForm;
const themes = @import("infrastructure/ui/toolkit.zig").theme;
const Theme = themes.Theme;
const uis = @import("infrastructure/ui/toolkit.zig").ui;
const Ui = uis.Ui;
const buttons = @import("infrastructure/ui/widgets.zig").button;
const dialogs = @import("infrastructure/ui/widgets.zig").dialog;

/// Whether `chosen` is `id`.
pub fn same(chosen: ?Id, id: Id) bool {
    const found = chosen orelse return false;
    return ids.eql(found, id);
}

fn kindOf(on: bool) buttons.Kind {
    return if (on) .primary else .secondary;
}

/// What a dialog's foot said: true when "Salvar" was pressed or the field submitted.
pub fn foot(ui: *Ui, theme: *const Theme, said: *contexts.Note, open: *bool) !bool {
    try dialogs.foot(ui);
    try dialogs.said(ui, theme, said.shown(ui.input.edits));
    try dialogs.actions(ui, theme);
    if (try buttons.button(ui, theme, .{ .name = "cancel" }, messages.text("ui.common.cancel"), .{})) open.* = false;
    const saved = try buttons.button(ui, theme, .{ .name = "save" }, messages.text("ui.common.save"), .{ .kind = .primary });
    try ui.close();
    try dialogs.end(ui);
    return saved;
}

/// The refusal in `said`, or the dialog closed; true when written.
pub fn settle(context: *const Context, refused: anytype, said: *contexts.Note, open: *bool) !bool {
    if (refused) |found| {
        said.set(try context.refusal(found));
        return false;
    }
    open.* = false;
    return true;
}

pub fn init(gpa: std.mem.Allocator) ProjectForm {
    return .{ .name = .init(gpa) };
}

pub fn deinit(self: *ProjectForm) void {
    self.name.deinit();
}

/// A new project, in `group`.
pub fn create(self: *ProjectForm, group: ?Id) !void {
    self.* = .{ .name = self.name, .open = true, .group = group };
    try self.name.set("");
}

pub fn change(self: *ProjectForm, project: stores.Project) !void {
    self.* = .{ .name = self.name, .open = true, .editing = project.id, .group = project.group };
    try self.name.set(project.name);
}

/// The project written, when it was.
pub fn build(self: *ProjectForm, ui: *Ui, theme: *const Theme, context: *Context) !?Id {
    if (!self.open) return null;
    const title = if (self.editing == null) messages.text("projects.ui.new") else messages.text("projects.ui.edit");
    if (try dialogs.begin(ui, theme, .{ .name = "project" }, title, 520)) self.open = false;

    const texts = @import("infrastructure/ui/widgets.zig").text;
    try texts.label(ui, theme, .{ .name = "name_label" }, messages.text("projects.ui.name"), .{ .kind = .tag });

    const fields = @import("infrastructure/ui/widgets.zig").field;
    const typed = try fields.field(ui, theme, .{ .name = "name" }, &self.name, .{ .placeholder = messages.text("projects.ui.name.example") });
    try texts.label(ui, theme, .{ .name = "group_label" }, messages.text("projects.ui.group"), .{ .kind = .tag });
    try groups(self, ui, theme, context);
    const saved = try foot(ui, theme, &self.said, &self.open);
    if (self.wait.take(context)) |answer| return if (try settle(context, answer.refusal, &self.said, &self.open)) self.asked else null;
    if (!saved and !typed.submitted) return null;
    const id = self.editing orelse ids.random(context.book.io);

    const actions = @import("infrastructure/ui/shell.zig").actions;
    const refused = try actions.saveProject(context.book, context.scratch, id, self.name.slice(), self.group);
    self.asked = id;
    if (self.wait.hold(context, refused)) return null;
    return if (try settle(context, refused, &self.said, &self.open)) id else null;
}

fn groups(self: *ProjectForm, ui: *Ui, theme: *const Theme, context: *Context) !void {
    const store = &context.book.ledger().projects;

    const project_names = @import("domain/projects.zig").project;
    const all = try project_names.sorted(context.scratch, stores.Group, store.groups.values());
    _ = try ui.open(.{ .name = "groups" }, .{ .axis = .row, .gap = ui.px(theme.space.small) });
    const loose = kindOf(self.group == null);
    if (try buttons.button(ui, theme, .{ .name = "none" }, messages.text("projects.ui.group.none"), .{ .kind = loose })) choose(self, ui, null);
    for (all, 0..) |group, index| {
        const kind = kindOf(same(self.group, group.id));
        if (try buttons.button(ui, theme, .{ .index = index }, group.name, .{ .kind = kind })) choose(self, ui, group.id);
    }
    try ui.close();
}

fn choose(self: *ProjectForm, ui: *Ui, group: ?Id) void {
    self.group = group;
    ui.input.edited();
}
