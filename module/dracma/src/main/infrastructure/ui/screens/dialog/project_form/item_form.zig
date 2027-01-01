//! The methods of `ItemForm`.
const std = @import("std");

const stores = @import("domain/ledger.zig").projects;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const types = @import("infrastructure/ui/screens/dialog/project_form/types.zig");
const ItemForm = types.ItemForm;
const themes = @import("infrastructure/ui/toolkit.zig").theme;
const Theme = themes.Theme;
const uis = @import("infrastructure/ui/toolkit.zig").ui;
const Ui = uis.Ui;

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

    const messages = @import("domain/shared.zig").messages;
    const title = if (self.editing == null) messages.text("projects.ui.item.new") else messages.text("projects.ui.item.edit");

    const dialogs = @import("infrastructure/ui/widgets.zig").dialog;
    if (try dialogs.begin(ui, theme, .{ .name = "item" }, title, 520)) self.open = false;

    const texts = @import("infrastructure/ui/widgets.zig").text;
    try texts.label(ui, theme, .{ .name = "description_label" }, messages.text("projects.ui.item.description"), .{ .kind = .tag });
    const example = messages.text("projects.ui.item.example");

    const fields = @import("infrastructure/ui/widgets.zig").field;
    const typed = try fields.field(ui, theme, .{ .name = "description" }, &self.description, .{ .placeholder = example });
    try texts.label(ui, theme, .{ .name = "account_label" }, messages.text("projects.ui.item.category"), .{ .kind = .tag });
    try categories(self, ui, theme, context);
    try texts.label(ui, theme, .{ .name = "value_label" }, messages.text("projects.ui.item.expected"), .{ .kind = .tag });

    const moneys = @import("infrastructure/ui/widgets.zig").money;
    const valued = try moneys.money(ui, theme, .{ .name = "value" }, &self.cents, .{});

    const project_form = @import("infrastructure/ui/screens/dialog/project_form/project_form.zig");
    const saved = try project_form.foot(ui, theme, &self.said, &self.open);
    if (self.wait.take(context)) |answer| return project_form.settle(context, answer.refusal, &self.said, &self.open);
    if (!saved and !typed.submitted and !valued.submitted) return false;

    const items = @import("domain/projects.zig").item;
    const spec: items.Spec = .{
        .id = self.editing orelse ids.random(context.book.io),
        .project = self.project,
        .account = self.account orelse @as(Id, @splat(0)),
        .description = self.description.slice(),
        .expected = .of(self.cents),
    };

    const actions = @import("infrastructure/ui/shell.zig").actions;
    const refused = try actions.saveItem(context.book, context.scratch, spec, self.editing == null);
    if (self.wait.hold(context, refused)) return false;
    return project_form.settle(context, refused, &self.said, &self.open);
}

/// The expense accounts without subaccounts, to choose one.
fn categories(self: *ItemForm, ui: *Ui, theme: *const Theme, context: *Context) !void {
    const chart = context.chart();
    var leaves: std.ArrayList(Id) = .empty;
    for (try chart.expenses(context.scratch)) |id| {
        if (!chart.hasChildren(id)) try leaves.append(context.scratch, id);
    }

    const pickers = @import("infrastructure/ui/screens/account_list.zig");
    const offer: pickers.Offer = .{ .all = leaves.items, .chosen = self.account, .height = 180 };
    if (try pickers.pick(ui, theme, .{ .name = "accounts" }, context, &self.list, offer)) |picked| self.account = picked;
}
