// imports: 18
//! The dialogs of the projects screen: a project (name and group), a group (name) and an item (description,
//! category of expense and the value expected).
const std = @import("std");

const stores = @import("domain/projects/store.zig");
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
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
fn foot(ui: *Ui, theme: *const Theme, said: *const contexts.Note, open: *bool) !bool {
    try dialogs.foot(ui);
    try dialogs.said(ui, theme, said.text());
    try dialogs.actions(ui, theme);
    if (try buttons.button(ui, theme, .{ .name = "cancel" }, "Cancelar", .{})) open.* = false;
    const saved = try buttons.button(ui, theme, .{ .name = "save" }, "Salvar", .{ .kind = .primary });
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
        const title = if (self.editing == null) "Novo projeto" else "Editar projeto";
        if (try dialogs.begin(ui, theme, .{ .name = "project" }, title, 520)) self.open = false;
        try texts.label(ui, theme, .{ .name = "name_label" }, "Nome", .{ .kind = .tag });
        const typed = try fields.field(ui, theme, .{ .name = "name" }, &self.name, .{ .placeholder = "Ex.: Reforma da sala" });
        try texts.label(ui, theme, .{ .name = "group_label" }, "Grupo", .{ .kind = .tag });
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
        if (try buttons.button(ui, theme, .{ .name = "none" }, "Sem grupo", .{ .kind = kindOf(self.group == null) })) self.group = null;
        for (all, 0..) |group, index| {
            const kind = kindOf(same(self.group, group.id));
            if (try buttons.button(ui, theme, .{ .index = index }, group.name, .{ .kind = kind })) self.group = group.id;
        }
        try ui.close();
    }
};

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
        if (try dialogs.begin(ui, theme, .{ .name = "group" }, "Novo grupo", 440)) self.open = false;
        try texts.label(ui, theme, .{ .name = "name_label" }, "Nome", .{ .kind = .tag });
        const typed = try fields.field(ui, theme, .{ .name = "name" }, &self.name, .{ .placeholder = "Ex.: Casa" });
        const saved = try foot(ui, theme, &self.said, &self.open);
        if (self.wait.take(context)) |answer| return settle(context, answer.refusal, &self.said, &self.open);
        if (!saved and !typed.submitted) return false;
        const refused = try actions.saveGroup(context.book, context.scratch, ids.random(context.book.io), self.name.slice());
        if (self.wait.hold(context, refused)) return false;
        return settle(context, refused, &self.said, &self.open);
    }
};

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
        const title = if (self.editing == null) "Novo item" else "Editar item";
        if (try dialogs.begin(ui, theme, .{ .name = "item" }, title, 520)) self.open = false;
        try texts.label(ui, theme, .{ .name = "description_label" }, "Descrição", .{ .kind = .tag });
        const typed = try fields.field(ui, theme, .{ .name = "description" }, &self.description, .{ .placeholder = "Ex.: Piso" });
        try texts.label(ui, theme, .{ .name = "account_label" }, "Categoria", .{ .kind = .tag });
        try self.categories(ui, theme, context);
        try texts.label(ui, theme, .{ .name = "value_label" }, "Esperado", .{ .kind = .tag });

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
