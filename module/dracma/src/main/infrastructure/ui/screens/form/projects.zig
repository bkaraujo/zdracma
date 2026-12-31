// imports: 19
//! Projetos: at the side, the groups of projects, one open at a time, each project with how far it went; the projects
//! without a group; and the archived ones, out of the main list, behind their own toggle. At the right, the project
//! chosen. The search of the projects is at the side, over the list. "Novo projeto" in the screen's tools, "Novo
//! grupo" at the side; arquivar asks first, and an archived project is
//! read only until reopened. The list and the project come from their reports (`reported.zig`): in the client mode
//! the server computes them.
const std = @import("std");

const records = @import("application/usecases/records_use_case.zig");
const project_names = @import("domain/projects/project.zig");
const stores = @import("domain/projects/store.zig");
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const messages = @import("domain/shared.zig").messages;
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const archives = @import("infrastructure/ui/screens/dialog/project_archive.zig");
const forms = @import("infrastructure/ui/screens/dialog/project_form.zig");
const views = @import("infrastructure/ui/screens/form/project_view.zig");
const reported = @import("infrastructure/ui/screens/form/reported.zig");
const actions = @import("infrastructure/ui/shell/actions.zig");
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const Theme = themes.Theme;
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const editors = @import("infrastructure/ui/widgets/editor.zig");
const texts = @import("infrastructure/ui/widgets/text.zig");

/// A group of the side and its open projects.
const Folder = struct { group: stores.Group, inside: []const records.ProjectCard };

/// A project of the main list and whether it is the one chosen.
const Listed = struct { project: records.ProjectCard, on: bool };

/// The state of the screen: the project chosen, what is open at the side, the dialogs and the two reports.
pub const Projects = struct {
    chosen: ?Id = null,
    /// The group shown open: only one at a time.
    opened: ?Id = null,
    /// The archived projects are listed.
    shelf: bool = false,
    archive: archives.Archive = .{},
    said: contexts.Note = .{},
    view: views.View = .{},
    project: forms.ProjectForm,
    group: forms.GroupForm,
    item: forms.ItemForm,
    /// The search of the side: the projects whose name has it.
    filter: editors.Editor,
    /// The groups and projects of the side.
    list: reported.Reported,
    /// The project chosen.
    one: reported.Reported,

    pub fn init(gpa: std.mem.Allocator) Projects {
        return .{
            .project = .init(gpa),
            .group = .init(gpa),
            .item = .init(gpa),
            .filter = .init(gpa),
            .list = .init(gpa),
            .one = .init(gpa),
        };
    }

    pub fn deinit(self: *Projects) void {
        self.list.deinit();
        self.one.deinit();
        self.filter.deinit();
        self.project.deinit();
        self.group.deinit();
        self.item.deinit();
    }

    pub fn build(self: *Projects, ui: *Ui, theme: *const Theme, context: *Context) !void {
        if (context.acted) try self.project.create(self.opened);
        const listed = try self.list.get(context, .projects);
        _ = try ui.open(.{ .name = "screen" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = ui.px(theme.space.medium) });
        const view = switch (listed) {
            .ready => |report| &report.projects,
            else => {
                try reported.placeholder(ui, theme, listed);
                return ui.close();
            },
        };
        const shown = try self.shownProject(context, view);
        _ = try ui.open(.{ .name = "body" }, .{ .axis = .row, .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = ui.px(theme.space.large) });
        try self.aside(ui, theme, context, view);
        switch (shown) {
            .project => |project| try self.act(context, project, try self.view.build(ui, theme, context, project)),
            .waiting => |found| try reported.placeholder(ui, theme, found),
            .none => {
                const text = messages.text("projects.ui.none_open");
                try texts.label(ui, theme, .{ .name = "none" }, text, .{ .kind = .muted, .width = .{ .grow = 1 } });
            },
        }
        try ui.close();
        try ui.close();
    }

    /// What stands beside the list: the project chosen, that its report is on its way, or that none is chosen.
    const Detail = union(enum) { none, waiting: reported.Found, project: *const records.Project };

    /// The project chosen, once its report came; one that is no longer there is chosen no more, and another is.
    fn shownProject(self: *Projects, context: *Context, view: *const records.Projects) !Detail {
        // Twice: the one chosen may be gone, and then the first open one is shown.
        for (0..2) |_| {
            const id = try self.current(context, view) orelse break;
            const found = try self.one.get(context, .{ .project = id });
            const report = switch (found) {
                .ready => |ready| ready,
                else => return .{ .waiting = found },
            };
            if (report.project) |*project| return .{ .project = project };
            self.chosen = null;
        }
        return .none;
    }

    pub fn overlays(self: *Projects, ui: *Ui, theme: *const Theme, context: *Context) !void {
        if (try self.project.build(ui, theme, context)) |id| {
            self.chosen = id;
            self.reveal(self.project.group);
        }
        _ = try self.group.build(ui, theme, context);
        _ = try self.item.build(ui, theme, context);
        const id = try self.confirmed(ui, theme, context) orelse return;
        const refused = try actions.archiveProject(context.book, context.scratch, id, context.today);
        try self.tell(context, refused);
        if (refused == null) self.shelf = true;
    }

    /// The project Arquivar was confirmed for. The dialog says the balance, so it waits for the report of the project;
    /// for one that is no longer there it closes.
    fn confirmed(self: *Projects, ui: *Ui, theme: *const Theme, context: *Context) !?Id {
        const id = self.archive.confirming orelse return null;
        const found = try self.one.get(context, .{ .project = id });
        const report = switch (found) {
            .ready => |ready| ready,
            else => return null,
        };
        const project = report.project orelse {
            self.archive.confirming = null;
            return null;
        };
        return self.archive.build(ui, theme, context, project);
    }

    /// The project chosen; the first open one, by name, when none was.
    fn current(self: *Projects, context: *const Context, view: *const records.Projects) !?Id {
        if (self.chosen) |id| return id;
        const Card = records.ProjectCard;
        var open: std.ArrayList(Card) = .empty;
        for (view.groups) |group| try open.appendSlice(context.scratch, group.projects);
        if (open.items.len == 0) return null;
        const first = (try project_names.sorted(context.scratch, Card, open.items))[0].id;
        self.chosen = first;
        for (view.groups) |group| {
            for (group.projects) |card| {
                if (ids.eql(card.id, first)) self.reveal(group.id);
            }
        }
        return first;
    }

    /// Opens the group of the project chosen; one without a group leaves the side as it is.
    fn reveal(self: *Projects, group: ?Id) void {
        self.opened = group orelse self.opened;
    }

    fn act(self: *Projects, context: *Context, project: *const records.Project, pressed: views.Pressed) !void {
        switch (pressed) {
            .none => return,
            .archive => self.archive.confirming = project.id,
            .edit => try self.project.change(.{ .id = project.id, .name = project.name, .group = project.group }),
            .add => try self.item.create(project.id),
            .reopen => try self.tell(context, try actions.archiveProject(context.book, context.scratch, project.id, null)),
            .item => |item| {
                if (project.archived != null) {
                    self.said.set(try context.refusal(project_names.archived(project.id)));
                    return context.warn(self.said.text());
                }
                try self.item.change(.{
                    .id = item.id,
                    .project = project.id,
                    .account = item.account,
                    .description = item.description,
                    .expected = item.expected,
                });
            },
        }
        if (pressed != .reopen) self.said.set("");
    }

    /// Why arquivar or reabrir was refused: the buttons are shown only when they can be done, but it may not be kept.
    fn tell(self: *Projects, context: *const Context, refused: anytype) !void {
        self.said.set(if (refused) |found| try context.refusal(found) else "");
        if (self.said.len > 0) context.warn(self.said.text());
    }

    fn aside(self: *Projects, ui: *Ui, theme: *const Theme, context: *Context, view: *const records.Projects) !void {
        const cards = @import("infrastructure/ui/widgets/card.zig");
        // 31 parts of 100 of a narrow screen: the project beside it (`project_view.zig`) takes the others.
        try cards.begin(ui, theme, .{ .name = "aside" }, .{ .width = .{ .upto = .{ .most = ui.px(300), .weight = 31 } } });
        // No taller than the screen: the groups scroll.
        ui.shape().shrinks = true;
        _ = try ui.open(.{ .name = "head" }, .{ .axis = .row, .width = .{ .grow = 1 }, .cross = .center });
        try texts.label(ui, theme, .{ .name = "title" }, messages.text("projects.ui.groups"), .{ .kind = .strong, .width = .{ .grow = 1 } });

        const buttons = @import("infrastructure/ui/widgets/button.zig");
        const fresh = messages.text("projects.ui.group.new");
        if (try buttons.button(ui, theme, .{ .name = "new_group" }, fresh, .{ .dense = true })) try self.group.create();
        try ui.close();

        const searches = @import("infrastructure/ui/widgets/search.zig");
        _ = try searches.search(ui, theme, .{ .name = "search" }, &self.filter, messages.text("projects.ui.search.short"));
        context.search = self.filter.slice();

        const scrollers = @import("infrastructure/ui/widgets/scroller.zig");
        try scrollers.shrinking(ui, ui.px(theme.space.medium), .fit);
        _ = try ui.open(.{ .name = "groups" }, .{ .width = .{ .grow = 1 }, .gap = ui.px(theme.space.small) });
        for (view.all_groups, 0..) |group, index| {
            try self.folder(ui, theme, context, index, .{ .group = group, .inside = try members(context, view, group.id) });
        }
        try ui.close();
        const loose = try members(context, view, null);
        if (loose.len > 0) try self.entries(ui, theme, context, .{ .name = "loose" }, loose);
        try self.archived(ui, theme, context, view.archived);
        try scrollers.endShrinking(ui);
        try cards.end(ui);
    }

    // parameters: 6
    /// A group: its name and how many projects it has; open, its projects.
    fn folder(self: *Projects, ui: *Ui, theme: *const Theme, context: *Context, index: usize, shown: Folder) !void {
        _ = try ui.open(.{ .index = index }, .{ .width = .{ .grow = 1 }, .gap = ui.px(theme.space.small) });
        // While searching every group is open, so what is found shows.
        const open = searching(context) or forms.same(self.opened, shown.group.id);
        if (try toggle(ui, theme, context, shown.group.name, shown.inside.len, open)) self.opened = if (open) null else shown.group.id;
        if (open) try self.entries(ui, theme, context, .{ .name = "projects" }, shown.inside);
        try ui.close();
    }

    // parameters: 6
    fn entries(self: *Projects, ui: *Ui, theme: *const Theme, context: *Context, key: uis.Key, inside: []const records.ProjectCard) !void {
        _ = try ui.open(key, .{ .width = .{ .grow = 1 }, .gap = ui.px(theme.space.small) });
        for (inside, 0..) |project, index| {
            const listed: Listed = .{ .project = project, .on = forms.same(self.chosen, project.id) };
            if (try entry(ui, theme, context, index, listed)) self.chosen = project.id;
        }
        try ui.close();
    }

    /// The archived projects, behind their toggle: name, group and the day.
    fn archived(self: *Projects, ui: *Ui, theme: *const Theme, context: *Context, all: []const records.ArchivedProject) !void {
        _ = try ui.open(.{ .name = "shelf" }, .{ .width = .{ .grow = 1 }, .gap = ui.px(theme.space.small) });
        const open = self.shelf or (searching(context) and foundArchived(context, all));
        if (try toggle(ui, theme, context, messages.text("projects.ui.archived"), all.len, open)) self.shelf = !open;
        _ = try ui.open(.{ .name = "projects" }, .{ .width = .{ .grow = 1 }, .gap = ui.px(theme.space.small) });
        var index: usize = 0;
        for (all) |project| {
            if (!open or !context.matches(project.name)) continue;
            const when = try contexts.day(context.scratch, project.on);
            const note = try messages.fill(context.scratch, "projects.ui.archived_on", &.{
                .{ .name = "group", .value = .{ .text = project.group } },
                .{ .name = "day", .value = .{ .text = when } },
            });
            if (try shelved(ui, theme, index, project.name, note, forms.same(self.chosen, project.id))) self.chosen = project.id;
            index += 1;
        }
        try ui.close();
        try ui.close();
    }
};

fn searching(context: *const Context) bool {
    return std.mem.trim(u8, context.search, " ").len > 0;
}

/// Whether the search finds an archived project.
fn foundArchived(context: *const Context, all: []const records.ArchivedProject) bool {
    for (all) |project| {
        if (context.matches(project.name)) return true;
    }
    return false;
}

/// The open projects of `group` (none: those without a group) that the search finds.
fn members(context: *const Context, view: *const records.Projects, group: ?Id) ![]const records.ProjectCard {
    var found: std.ArrayList(records.ProjectCard) = .empty;
    for (view.groups) |each| {
        const wanted = if (group) |id| forms.same(each.id, id) else each.id == null;
        if (!wanted) continue;
        for (each.projects) |card| {
            if (context.matches(card.name)) try found.append(context.scratch, card);
        }
    }
    return found.items;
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

/// A project of the main list: its name, what it spent of what it expects and a bar of it.
fn entry(ui: *Ui, theme: *const Theme, context: *Context, index: usize, listed: Listed) !bool {
    const state = try place(ui, theme, index, listed.on);
    _ = try ui.open(.{ .name = "line" }, .{ .axis = .row, .width = .{ .grow = 1 }, .gap = ui.px(theme.space.medium) });
    try texts.label(ui, theme, .{ .name = "name" }, listed.project.name, .{ .width = .{ .grow = 1 } });
    const share = try contexts.share(context.scratch, listed.project.progress);
    try texts.label(ui, theme, .{ .name = "share" }, share, .{ .kind = .caption });
    try ui.close();
    try views.bar(ui, theme, .{ .name = "bar" }, views.part(listed.project.progress));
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
