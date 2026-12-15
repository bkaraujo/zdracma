// imports: 17
//! The dialogs of the projects screen: a project (name and group), a group (name) and an item (description,
//! category of expense and the value expected).
const std = @import("std");
const ids = @import("domain/id.zig");
const stores = @import("domain/project/store.zig");
const project_names = @import("domain/project/project.zig");
const items = @import("domain/project/item.zig");
const uis = @import("ui/ui.zig");
const themes = @import("ui/theme.zig");
const editors = @import("ui/widgets/editor.zig");
const texts = @import("ui/widgets/text.zig");
const buttons = @import("ui/widgets/button.zig");
const fields = @import("ui/widgets/field.zig");
const dialogs = @import("ui/widgets/dialog.zig");
const moneys = @import("ui/widgets/money.zig");
const lists = @import("ui/widgets/list.zig");
const tables = @import("ui/widgets/table.zig");
const pickers = @import("app/screens/account_list.zig");
const contexts = @import("app/screens/context.zig");
const actions = @import("app/actions.zig");
const Context = contexts.Context;
const Ui = uis.Ui;
const Id = ids.Id;
const Theme = themes.Theme;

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
    if (said.len > 0) try texts.label(ui, theme, .{ .name = "said" }, said.text(), .{ .color = theme.palette.negative });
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
    open: bool = false,
    /// The project changed; null for a new one.
    editing: ?Id = null,
    name: editors.Editor,
    group: ?Id = null,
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
        if (!saved and !typed.submitted) return null;
        const id = self.editing orelse ids.random(context.book.io);
        const refused = try actions.saveProject(context.book, context.scratch, id, self.name.slice(), self.group);
        return if (try settle(context, refused, &self.said, &self.open)) id else null;
    }

    fn groups(self: *ProjectForm, ui: *Ui, theme: *const Theme, context: *Context) !void {
        const store = &context.book.ledger().projects;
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
        if (!saved and !typed.submitted) return false;
        const refused = try actions.saveGroup(context.book, context.scratch, ids.random(context.book.io), self.name.slice());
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
    scroll: lists.Scroll = .{},
    said: contexts.Note = .{},

    pub fn init(gpa: std.mem.Allocator) ItemForm {
        return .{ .description = .init(gpa) };
    }

    pub fn deinit(self: *ItemForm) void {
        self.description.deinit();
    }

    pub fn create(self: *ItemForm, project: Id) !void {
        self.* = .{ .description = self.description, .open = true, .project = project };
        try self.description.set("");
    }

    pub fn change(self: *ItemForm, item: stores.Item) !void {
        const values: ItemForm = .{ .description = self.description, .open = true, .editing = item.id, .project = item.project };
        self.* = values;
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
        const valued = try moneys.money(ui, theme, .{ .name = "value" }, &self.cents, .{});
        const saved = try foot(ui, theme, &self.said, &self.open);
        if (!saved and !typed.submitted and !valued.submitted) return false;
        const spec: items.Spec = .{
            .id = self.editing orelse ids.random(context.book.io),
            .project = self.project,
            .account = self.account orelse @as(Id, @splat(0)),
            .description = self.description.slice(),
            .expected = .of(self.cents),
        };
        const refused = try actions.saveItem(context.book, context.scratch, spec, self.editing == null);
        return settle(context, refused, &self.said, &self.open);
    }

    /// The expense accounts without subaccounts, to choose one.
    fn categories(self: *ItemForm, ui: *Ui, theme: *const Theme, context: *Context) !void {
        const chart = context.chart();
        var leaves: std.ArrayList(Id) = .empty;
        for (try chart.expenses(context.scratch)) |id| {
            if (!chart.hasChildren(id)) try leaves.append(context.scratch, id);
        }
        const rows: lists.Rows = .{ .count = leaves.items.len, .height = ui.px(theme.row) };
        const range = try lists.begin(ui, theme, .{ .name = "accounts" }, &self.scroll, rows, .{ .height = .{ .fixed = ui.px(180) } });
        for (leaves.items[range.first..range.end], range.first..) |id, index| {
            const picked = same(self.account, id);
            if ((try tables.row(ui, theme, index, picked)).clicked) self.account = id;
            try texts.label(ui, theme, .{ .name = "name" }, try pickers.indented(context, id), .{ .width = .{ .grow = 1 } });
            try tables.endRow(ui);
        }
        try lists.end(ui);
    }
};
