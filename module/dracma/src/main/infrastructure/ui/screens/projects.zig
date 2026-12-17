// imports: 17
//! Projetos: at the side, the groups of projects, one open at a time, each project with how far it went; the projects
//! without a group; and the archived ones, out of the main list, behind their own toggle. At the right, the project
//! chosen. The search of the projects is at the side, over the list. "Novo projeto" in the screen's tools, "Novo
//! grupo" at the side; arquivar asks first, and an archived project is
//! read only until reopened.
const std = @import("std");

const actions = @import("infrastructure/ui/shell/actions.zig");
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const forms = @import("infrastructure/ui/screens/project_form.zig");
const views = @import("infrastructure/ui/screens/project_view.zig");
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const project_names = @import("domain/projects/project.zig");
const reports = @import("domain/projects/report.zig");
const stores = @import("domain/projects/store.zig");
const Project = stores.Project;
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const Theme = themes.Theme;
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const buttons = @import("infrastructure/ui/widgets/button.zig");
const editors = @import("infrastructure/ui/widgets/editor.zig");
const texts = @import("infrastructure/ui/widgets/text.zig");

/// A group of the side and its open projects.
const Folder = struct { group: stores.Group, inside: []const Project };

pub const Projects = struct {
    chosen: ?Id = null,
    /// The group shown open: only one at a time.
    opened: ?Id = null,
    /// The archived projects are listed.
    shelf: bool = false,
    /// The project whose Arquivar was pressed: the dialog asks first.
    confirming: ?Project = null,
    said: contexts.Note = .{},
    view: views.View = .{},
    project: forms.ProjectForm,
    group: forms.GroupForm,
    item: forms.ItemForm,
    /// The search of the side: the projects whose name has it.
    filter: editors.Editor,

    pub fn init(gpa: std.mem.Allocator) Projects {
        return .{ .project = .init(gpa), .group = .init(gpa), .item = .init(gpa), .filter = .init(gpa) };
    }

    pub fn deinit(self: *Projects) void {
        self.filter.deinit();
        self.project.deinit();
        self.group.deinit();
        self.item.deinit();
    }

    pub fn build(self: *Projects, ui: *Ui, theme: *const Theme, context: *Context) !void {
        if (context.acted) try self.project.create(self.opened);
        const chosen = try self.current(context);
        _ = try ui.open(.{ .name = "screen" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = ui.px(theme.space.medium) });
        if (self.said.len > 0) try texts.label(ui, theme, .{ .name = "said" }, self.said.text(), .{ .color = theme.palette.negative });
        _ = try ui.open(.{ .name = "body" }, .{ .axis = .row, .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = ui.px(theme.space.large) });
        try self.aside(ui, theme, context);
        if (chosen) |project| {
            try self.act(context, project, try self.view.build(ui, theme, context, project));
        } else {
            const text = "Nenhum projeto aberto. Crie um em Novo projeto.";
            try texts.label(ui, theme, .{ .name = "none" }, text, .{ .kind = .muted, .width = .{ .grow = 1 } });
        }
        try ui.close();
        try ui.close();
    }

    pub fn overlays(self: *Projects, ui: *Ui, theme: *const Theme, context: *Context) !void {
        if (try self.project.build(ui, theme, context)) |id| {
            self.chosen = id;
            self.reveal(self.project.group);
        }
        _ = try self.group.build(ui, theme, context);
        _ = try self.item.build(ui, theme, context);
        try self.confirm(ui, theme, context);
    }

    /// The project chosen; the first open one when none (or a deleted one) was.
    fn current(self: *Projects, context: *const Context) !?Project {
        const store = &context.book.ledger().projects;
        if (self.chosen) |id| {
            if (store.projects.get(id)) |found| return found;
        }
        self.chosen = null;
        for (try project_names.sorted(context.scratch, Project, store.projects.values())) |found| {
            if (store.isArchived(found.id)) continue;
            self.chosen = found.id;
            self.reveal(found.group);
            return found;
        }
        return null;
    }

    /// Opens the group of the project chosen; one without a group leaves the side as it is.
    fn reveal(self: *Projects, group: ?Id) void {
        self.opened = group orelse self.opened;
    }

    fn act(self: *Projects, context: *Context, project: Project, pressed: views.Pressed) !void {
        switch (pressed) {
            .none => return,
            .archive => self.confirming = project,
            .edit => try self.project.change(project),
            .add => try self.item.create(project.id),
            .reopen => try self.tell(context, try actions.archiveProject(context.book, context.scratch, project.id, null)),
            .item => |item| {
                if (context.book.ledger().projects.isArchived(project.id)) {
                    return self.said.set(try context.refusal(project_names.archived(project.id)));
                }
                try self.item.change(item);
            },
        }
        if (pressed != .reopen) self.said.set("");
    }

    fn confirm(self: *Projects, ui: *Ui, theme: *const Theme, context: *Context) !void {
        const project = self.confirming orelse return;
        const title = try std.fmt.allocPrint(context.scratch, "Arquivar {s}?", .{project.name});

        const dialogs = @import("infrastructure/ui/widgets/dialog.zig");
        if (try dialogs.begin(ui, theme, .{ .name = "archive" }, title, 480)) self.confirming = null;
        const figures = views.summary(try reports.report(context.book.ledger(), context.scratch, project.id));
        const left = try context.amount(figures.expected.minus(figures.spent));
        const first = "O projeto sai da lista principal e fica somente leitura.";
        try texts.label(ui, theme, .{ .name = "text" }, first, .{ .kind = .muted, .width = .{ .grow = 1 } });
        const second = try std.fmt.allocPrint(context.scratch, "Saldo final de {s}. Você pode reabrir depois.", .{left});
        try texts.label(ui, theme, .{ .name = "left" }, second, .{ .kind = .muted, .width = .{ .grow = 1 } });
        try dialogs.actions(ui, theme);
        if (try buttons.button(ui, theme, .{ .name = "cancel" }, "Cancelar", .{})) self.confirming = null;
        const pressed = try buttons.button(ui, theme, .{ .name = "save" }, "Arquivar", .{ .kind = .primary });
        try ui.close();
        try dialogs.end(ui);
        if (!pressed) return;
        self.confirming = null;
        try self.tell(context, try actions.archiveProject(context.book, context.scratch, project.id, context.today));
        self.shelf = true;
    }

    // coverage: off
    /// Why arquivar or reabrir was refused: the buttons are shown only when they can be done.
    fn tell(self: *Projects, context: *const Context, refused: anytype) !void {
        self.said.set(if (refused) |found| try context.refusal(found) else "");
    }

    fn aside(self: *Projects, ui: *Ui, theme: *const Theme, context: *Context) !void {
        const store = &context.book.ledger().projects;
        const all = try project_names.sorted(context.scratch, Project, store.projects.values());

        const cards = @import("infrastructure/ui/widgets/card.zig");
        try cards.begin(ui, theme, .{ .name = "aside" }, .{ .width = .{ .fixed = ui.px(300) } });
        _ = try ui.open(.{ .name = "head" }, .{ .axis = .row, .width = .{ .grow = 1 }, .cross = .center });
        try texts.label(ui, theme, .{ .name = "title" }, "Grupos", .{ .kind = .strong, .width = .{ .grow = 1 } });
        if (try buttons.button(ui, theme, .{ .name = "new_group" }, "Novo grupo", .{ .dense = true })) try self.group.create();
        try ui.close();

        const fields = @import("infrastructure/ui/widgets/field.zig");
        _ = try fields.field(ui, theme, .{ .name = "search" }, &self.filter, .{ .placeholder = "Buscar projeto…" });
        context.search = self.filter.slice();
        _ = try ui.open(.{ .name = "groups" }, .{ .width = .{ .grow = 1 }, .gap = ui.px(theme.space.small) });
        for (try project_names.sorted(context.scratch, stores.Group, store.groups.values()), 0..) |group, index| {
            try self.folder(ui, theme, context, index, .{ .group = group, .inside = try members(context, all, group.id) });
        }
        try ui.close();
        const loose = try members(context, all, null);
        if (loose.len > 0) try self.entries(ui, theme, context, .{ .name = "loose" }, loose);
        try self.archived(ui, theme, context, all);
        try cards.end(ui);
    }

    // parameters: 6
    /// A group: its name and how many projects it has; open, its projects.
    fn folder(self: *Projects, ui: *Ui, theme: *const Theme, context: *Context, index: usize, shown: Folder) !void {
        _ = try ui.open(.{ .index = index }, .{ .width = .{ .grow = 1 }, .gap = ui.px(theme.space.small) });
        const open = forms.same(self.opened, shown.group.id);
        if (try toggle(ui, theme, context, shown.group.name, shown.inside.len, open)) self.opened = if (open) null else shown.group.id;
        if (open) try self.entries(ui, theme, context, .{ .name = "projects" }, shown.inside);
        try ui.close();
    }

    // parameters: 6
    fn entries(self: *Projects, ui: *Ui, theme: *const Theme, context: *Context, key: uis.Key, inside: []const Project) !void {
        _ = try ui.open(key, .{ .width = .{ .grow = 1 }, .gap = ui.px(theme.space.small) });
        for (inside, 0..) |project, index| {
            if (try entry(ui, theme, context, index, project, forms.same(self.chosen, project.id))) self.chosen = project.id;
        }
        try ui.close();
    }

    /// The archived projects, behind their toggle: name, group and the day.
    fn archived(self: *Projects, ui: *Ui, theme: *const Theme, context: *Context, all: []const Project) !void {
        const store = &context.book.ledger().projects;
        _ = try ui.open(.{ .name = "shelf" }, .{ .width = .{ .grow = 1 }, .gap = ui.px(theme.space.small) });
        if (try toggle(ui, theme, context, "Arquivados", store.archived.count(), self.shelf)) self.shelf = !self.shelf;
        _ = try ui.open(.{ .name = "projects" }, .{ .width = .{ .grow = 1 }, .gap = ui.px(theme.space.small) });
        var index: usize = 0;
        for (all) |project| {
            const day = store.archived.get(project.id) orelse continue;
            if (!self.shelf or !context.matches(project.name)) continue;
            const when = try contexts.day(context.scratch, day);
            const where = views.groupOf(store, project) orelse "Sem grupo";
            const note = try std.fmt.allocPrint(context.scratch, "{s} · arquivado em {s}", .{ where, when });
            if (try shelved(ui, theme, index, project.name, note, forms.same(self.chosen, project.id))) self.chosen = project.id;
            index += 1;
        }
        try ui.close();
        try ui.close();
    }
};

/// The open projects of `group` (none: those without a group) that the search finds.
fn members(context: *const Context, all: []const Project, group: ?Id) ![]const Project {
    const store = &context.book.ledger().projects;
    var found: std.ArrayList(Project) = .empty;
    for (all) |project| {
        if (store.isArchived(project.id) or !context.matches(project.name)) continue;
        if (inGroup(project, group)) try found.append(context.scratch, project);
    }
    return found.items;
}

fn inGroup(project: Project, group: ?Id) bool {
    const id = project.group orelse return group == null;
    return forms.same(group, id);
}

// parameters: 6
/// The head of a list that opens and closes: true when clicked.
fn toggle(ui: *Ui, theme: *const Theme, context: *Context, name: []const u8, count: usize, open: bool) !bool {
    const padding: uis.Insets = .symmetric(ui.px(theme.space.medium), ui.px(theme.space.small));
    _ = try ui.open(.{ .name = "toggle" }, .{ .axis = .row, .width = .{ .grow = 1 }, .padding = padding, .cross = .center });
    const state = try ui.interact(.{});
    const fill = if (open) theme.palette.pressed else if (state.hovered) theme.palette.hover else theme.palette.surface;
    try ui.paint(.{ .fill = .{ .color = fill, .radius = theme.radius } });
    try texts.label(ui, theme, .{ .name = "name" }, name, .{ .kind = .strong, .width = .{ .grow = 1 } });
    try texts.label(ui, theme, .{ .name = "count" }, try std.fmt.allocPrint(context.scratch, "{d}", .{count}), .{ .kind = .muted });
    try ui.close();
    return state.clicked;
}

// parameters: 6
/// A project of the main list: its name, what it spent of what it expects and a bar of it.
fn entry(ui: *Ui, theme: *const Theme, context: *Context, index: usize, project: Project, on: bool) !bool {
    const figures = views.summary(try reports.report(context.book.ledger(), context.scratch, project.id));
    const state = try place(ui, theme, index, on);
    _ = try ui.open(.{ .name = "line" }, .{ .axis = .row, .width = .{ .grow = 1 }, .gap = ui.px(theme.space.medium) });
    try texts.label(ui, theme, .{ .name = "name" }, project.name, .{ .width = .{ .grow = 1 } });
    const share = try contexts.percent(context.scratch, figures.spent.cents, figures.expected.cents);
    try texts.label(ui, theme, .{ .name = "share" }, share, .{ .kind = .caption });
    try ui.close();
    try views.bar(ui, theme, .{ .name = "bar" }, views.part(figures));
    try ui.close();
    return state.clicked;
}

// parameters: 6
fn shelved(ui: *Ui, theme: *const Theme, index: usize, name: []const u8, note: []const u8, on: bool) !bool {
    const state = try place(ui, theme, index, on);
    try texts.label(ui, theme, .{ .name = "name" }, name, .{ .width = .{ .grow = 1 } });
    try texts.label(ui, theme, .{ .name = "note" }, note, .{ .kind = .caption, .width = .{ .grow = 1 } });
    try ui.close();
    return state.clicked;
}

/// Opens a project of a list, painted as chosen or under the pointer.
fn place(ui: *Ui, theme: *const Theme, index: usize, on: bool) !uis.Interaction {
    const padding: uis.Insets = .symmetric(ui.px(theme.space.medium), ui.px(theme.space.small));
    _ = try ui.open(.{ .index = index }, .{ .width = .{ .grow = 1 }, .padding = padding, .gap = ui.px(theme.space.small) });
    const state = try ui.interact(.{});
    const p = theme.palette;
    const fill = if (on) p.selection else if (state.hovered) p.hover else p.surface;
    try ui.paint(.{ .fill = .{ .color = fill, .radius = theme.radius } });
    return state;
}
