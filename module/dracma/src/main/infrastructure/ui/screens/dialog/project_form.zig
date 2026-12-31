// imports: 19
//! The dialogs of the projects screen: a project (name and group), a group (name) and an item (description,
//! category of expense and the value expected).
const std = @import("std");

const stores = @import("domain/projects/store.zig");
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const messages = @import("domain/shared.zig").messages;
const pickers = @import("infrastructure/ui/screens/account_list.zig");
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const waits = @import("infrastructure/ui/screens/wait.zig");
const actions = @import("infrastructure/ui/shell/actions.zig");
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const Theme = themes.Theme;
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const buttons = @import("infrastructure/ui/widgets/button.zig");
const dialogs = @import("infrastructure/ui/widgets/dialog.zig");
const editors = @import("infrastructure/ui/widgets/editor.zig");
const fields = @import("infrastructure/ui/widgets/field.zig");
const lists = @import("infrastructure/ui/widgets/list.zig");
const tables = @import("infrastructure/ui/widgets/table.zig");
const texts = @import("infrastructure/ui/widgets/text.zig");

/// Whether `chosen` is `id`.
pub fn same(chosen: ?Id, id: Id) bool {
    const found = chosen orelse return false;
    return ids.eql(found, id);
}

fn kindOf(on: bool) buttons.Kind {
    return if (on) .primary else .secondary;
}

/// What a dialog's foot said: true when "Salvar" was pressed or the field submitted.
fn foot(ui: *Ui, theme: *const Theme, said: *contexts.Note, open: *bool) !bool {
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
fn settle(context: *const Context, refused: anytype, said: *contexts.Note, open: *bool) !bool {
    if (refused) |found| {
        said.set(try context.refusal(found));
        return false;
    }
    open.* = false;
    return true;
}

/// The dialog of a project, new or changed; `group` null is a project in no group.
pub const ProjectForm = struct {
    /// The project on its way to be kept.
    asked: Id = @splat(0),
    open: bool = false,
    /// The project changed; null for a new one.
    editing: ?Id = null,
    name: editors.Editor,
    group: ?Id = null,
    wait: waits.Wait = .{},
    said: contexts.Note = .{},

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
        try texts.label(ui, theme, .{ .name = "name_label" }, messages.text("projects.ui.name"), .{ .kind = .tag });
        const typed = try fields.field(ui, theme, .{ .name = "name" }, &self.name, .{ .placeholder = messages.text("projects.ui.name.example") });
        try texts.label(ui, theme, .{ .name = "group_label" }, messages.text("projects.ui.group"), .{ .kind = .tag });
        try self.groups(ui, theme, context);
        const saved = try foot(ui, theme, &self.said, &self.open);
        if (self.wait.take(context)) |answer| return if (try settle(context, answer.refusal, &self.said, &self.open)) self.asked else null;
        if (!saved and !typed.submitted) return null;
        const id = self.editing orelse ids.random(context.book.io);
        const refused = try actions.saveProject(context.book, context.scratch, id, self.name.slice(), self.group);
        self.asked = id;
        if (self.wait.hold(context, refused)) return null;
        return if (try settle(context, refused, &self.said, &self.open)) id else null;
    }

    fn groups(self: *ProjectForm, ui: *Ui, theme: *const Theme, context: *Context) !void {
        const store = &context.book.ledger().projects;

        const project_names = @import("domain/projects/project.zig");
        const all = try project_names.sorted(context.scratch, stores.Group, store.groups.values());
        _ = try ui.open(.{ .name = "groups" }, .{ .axis = .row, .gap = ui.px(theme.space.small) });
        const loose = kindOf(self.group == null);
        if (try buttons.button(ui, theme, .{ .name = "none" }, messages.text("projects.ui.group.none"), .{ .kind = loose })) self.choose(ui, null);
        for (all, 0..) |group, index| {
            const kind = kindOf(same(self.group, group.id));
            if (try buttons.button(ui, theme, .{ .index = index }, group.name, .{ .kind = kind })) self.choose(ui, group.id);
        }
        try ui.close();
    }

    fn choose(self: *ProjectForm, ui: *Ui, group: ?Id) void {
        self.group = group;
        ui.input.edited();
    }
};

/// The dialog of a new group: an existing one is not changed here.
pub const GroupForm = struct {
    open: bool = false,
    name: editors.Editor,
    wait: waits.Wait = .{},
    said: contexts.Note = .{},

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
        if (try dialogs.begin(ui, theme, .{ .name = "group" }, messages.text("projects.ui.group.new"), 440)) self.open = false;
        try texts.label(ui, theme, .{ .name = "name_label" }, messages.text("projects.ui.name"), .{ .kind = .tag });
        const typed = try fields.field(ui, theme, .{ .name = "name" }, &self.name, .{ .placeholder = messages.text("projects.ui.group.example") });
        const saved = try foot(ui, theme, &self.said, &self.open);
        if (self.wait.take(context)) |answer| return settle(context, answer.refusal, &self.said, &self.open);
        if (!saved and !typed.submitted) return false;
        const refused = try actions.saveGroup(context.book, context.scratch, ids.random(context.book.io), self.name.slice());
        if (self.wait.hold(context, refused)) return false;
        return settle(context, refused, &self.said, &self.open);
    }
};

/// The dialog of an item of `project`, new or changed: `account` is its category, `cents` the value expected.
pub const ItemForm = struct {
    open: bool = false,
    /// The item changed; null for a new one.
    editing: ?Id = null,
    project: Id = @splat(0),
    description: editors.Editor,
    account: ?Id = null,
    cents: i64 = 0,
    list: pickers.List,
    wait: waits.Wait = .{},
    said: contexts.Note = .{},

    pub fn init(gpa: std.mem.Allocator) ItemForm {
        return .{ .description = .init(gpa), .list = .init(gpa) };
    }

    pub fn deinit(self: *ItemForm) void {
        self.description.deinit();
        self.list.deinit();
    }

    pub fn create(self: *ItemForm, project: Id) !void {
        self.* = .{ .description = self.description, .list = self.list, .open = true, .project = project };
        self.list.reset();
        try self.description.set("");
    }

    pub fn change(self: *ItemForm, item: stores.Item) !void {
        const values: ItemForm = .{ .description = self.description, .list = self.list, .open = true, .editing = item.id, .project = item.project };
        self.* = values;
        self.list.reset();
        self.account = item.account;
        self.cents = item.expected.cents;
        try self.description.set(item.description);
    }

    pub fn build(self: *ItemForm, ui: *Ui, theme: *const Theme, context: *Context) !bool {
        if (!self.open) return false;
        const title = if (self.editing == null) messages.text("projects.ui.item.new") else messages.text("projects.ui.item.edit");
        if (try dialogs.begin(ui, theme, .{ .name = "item" }, title, 520)) self.open = false;
        try texts.label(ui, theme, .{ .name = "description_label" }, messages.text("projects.ui.item.description"), .{ .kind = .tag });
        const example = messages.text("projects.ui.item.example");
        const typed = try fields.field(ui, theme, .{ .name = "description" }, &self.description, .{ .placeholder = example });
        try texts.label(ui, theme, .{ .name = "account_label" }, messages.text("projects.ui.item.category"), .{ .kind = .tag });
        try self.categories(ui, theme, context);
        try texts.label(ui, theme, .{ .name = "value_label" }, messages.text("projects.ui.item.expected"), .{ .kind = .tag });

        const moneys = @import("infrastructure/ui/widgets/money.zig");
        const valued = try moneys.money(ui, theme, .{ .name = "value" }, &self.cents, .{});
        const saved = try foot(ui, theme, &self.said, &self.open);
        if (self.wait.take(context)) |answer| return settle(context, answer.refusal, &self.said, &self.open);
        if (!saved and !typed.submitted and !valued.submitted) return false;

        const items = @import("domain/projects/item.zig");
        const spec: items.Spec = .{
            .id = self.editing orelse ids.random(context.book.io),
            .project = self.project,
            .account = self.account orelse @as(Id, @splat(0)),
            .description = self.description.slice(),
            .expected = .of(self.cents),
        };
        const refused = try actions.saveItem(context.book, context.scratch, spec, self.editing == null);
        if (self.wait.hold(context, refused)) return false;
        return settle(context, refused, &self.said, &self.open);
    }

    /// The expense accounts without subaccounts, to choose one.
    fn categories(self: *ItemForm, ui: *Ui, theme: *const Theme, context: *Context) !void {
        const chart = context.chart();
        var leaves: std.ArrayList(Id) = .empty;
        for (try chart.expenses(context.scratch)) |id| {
            if (!chart.hasChildren(id)) try leaves.append(context.scratch, id);
        }
        const offer: pickers.Offer = .{ .all = leaves.items, .chosen = self.account, .height = 180 };
        if (try pickers.pick(ui, theme, .{ .name = "accounts" }, context, &self.list, offer)) |picked| self.account = picked;
    }
};
