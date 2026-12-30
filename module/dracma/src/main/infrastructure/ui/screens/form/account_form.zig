// imports: 17
//! The dialog of an account: new or changed. Name, then its type and the group it goes under, each a dropdown with a
//! filter. The groups offered are the accounting accounts whose root takes the type (`chart_edit.accepts`), in the
//! chart's order, indented; picking a type the group does not take leaves the group to be chosen again.
const std = @import("std");

const chart_edit = @import("domain/ledger/chart_edit.zig");
const kind = @import("domain/ledger/kind.zig");
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const messages = @import("domain/shared/messages.zig");
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const waits = @import("infrastructure/ui/screens/wait.zig");
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const dropdowns = @import("infrastructure/ui/widgets/dropdown.zig");
const editors = @import("infrastructure/ui/widgets/editor.zig");
const texts = @import("infrastructure/ui/widgets/text.zig");

/// The types in the order the list offers them.
const types = [_]kind.Type{ .bank, .cash, .credit, .broker, .asset, .liability, .equity, .income, .expense };

/// The dialog between frames; `parent` is the group chosen, null while it is still to choose.
pub const Form = struct {
    open: bool = false,
    /// The account changed; null for a new one.
    editing: ?Id = null,
    name: editors.Editor,
    type: kind.Type = .expense,
    parent: ?Id = null,
    kinds: dropdowns.Dropdown,
    parents: dropdowns.Dropdown,
    wait: waits.Wait = .{},
    said: contexts.Note = .{},

    pub fn init(gpa: std.mem.Allocator) Form {
        return .{ .name = .init(gpa), .kinds = .init(gpa), .parents = .init(gpa) };
    }

    pub fn deinit(self: *Form) void {
        self.name.deinit();
        self.kinds.deinit();
        self.parents.deinit();
    }

    /// A new account under `parent`, of its type; with no group when `parent` takes no account.
    pub fn create(self: *Form, context: *const Context, parent: ?Id) !void {
        self.reopen(null, .expense, parent);
        try self.name.set("");
        const id = parent orelse return;
        const chart = context.chart();
        self.type = chart.get(id).type;
        if (!chart_edit.accepts(chart, chart.get(id), self.type)) self.parent = null;
    }

    pub fn change(self: *Form, context: *const Context, id: Id) !void {
        const account = context.chart().get(id);
        self.reopen(id, account.type, account.parent);
        try self.name.set(account.name);
    }

    fn reopen(self: *Form, editing: ?Id, type_: kind.Type, parent: ?Id) void {
        const kept: Form = .{ .name = self.name, .kinds = self.kinds, .parents = self.parents };
        self.* = kept;
        self.open = true;
        self.editing = editing;
        self.type = type_;
        self.parent = parent;
        self.kinds.reset();
        self.parents.reset();
    }

    /// The dialog over the screen; true when the book changed.
    pub fn build(self: *Form, ui: *Ui, theme: *const themes.Theme, context: *Context) !bool {
        if (!self.open) return false;
        const title = if (self.editing == null) messages.text("chart.ui.new") else messages.text("chart.ui.edit");
        _ = dropdowns.dismiss(ui, &self.kinds);
        _ = dropdowns.dismiss(ui, &self.parents);

        const dialogs = @import("infrastructure/ui/widgets/dialog.zig");
        if (try dialogs.begin(ui, theme, .{ .name = "account" }, title, 560)) self.open = false;
        try texts.label(ui, theme, .{ .name = "name_label" }, messages.text("chart.ui.name"), .{ .kind = .tag });

        const fields = @import("infrastructure/ui/widgets/field.zig");
        const typed = try fields.field(ui, theme, .{ .name = "name" }, &self.name, .{ .placeholder = messages.text("chart.ui.name.example") });
        const offered = try self.offers(context);
        try self.choices(ui, theme, offered);
        try dialogs.foot(ui);
        try dialogs.said(ui, theme, self.said.shown(ui.input.edits));
        try dialogs.actions(ui, theme);

        const buttons = @import("infrastructure/ui/widgets/button.zig");
        if (try buttons.button(ui, theme, .{ .name = "cancel" }, messages.text("ui.common.cancel"), .{})) self.open = false;
        const saved = try buttons.button(ui, theme, .{ .name = "save" }, messages.text("ui.common.save"), .{ .kind = .primary });
        try ui.close();
        try dialogs.above(ui);
        try self.popups(ui, theme, context, offered);
        try dialogs.close(ui);
        if (self.wait.take(context)) |answer| return self.answered(context, answer.refusal);
        if (!saved and !typed.submitted) return false;
        return self.save(context);
    }

    /// What the two lists offer: the types, and the groups that take the type with their accounts.
    const Offers = struct { types: []const dropdowns.Option, groups: []const dropdowns.Option, accounts: []const Id };

    fn offers(self: *const Form, context: *const Context) !Offers {
        const names = @import("infrastructure/ui/screens/names.zig");
        const kinds = try context.scratch.alloc(dropdowns.Option, types.len);
        for (types, kinds) |each, *option| option.* = .{ .text = names.types.get(each) };
        const chart = context.chart();
        const all = try chart.ordered(context.scratch, try chart.rootIds(context.scratch));
        var groups: std.ArrayList(dropdowns.Option) = .empty;
        var accounts: std.ArrayList(Id) = .empty;

        const pickers = @import("infrastructure/ui/screens/account_list.zig");
        for (all) |id| {
            if (!self.takes(context, id)) continue;
            try groups.append(context.scratch, .{ .text = context.name(id), .depth = pickers.depthOf(context, id) });
            try accounts.append(context.scratch, id);
        }
        return .{ .types = kinds, .groups = groups.items, .accounts = accounts.items };
    }

    /// Whether the group `id` takes the type, and is not the account changed or under it. The group it is already in
    /// stays, even past the levels a new account may be at.
    fn takes(self: *const Form, context: *const Context, id: Id) bool {
        const chart = context.chart();
        if (self.editing) |editing| if (chart.within(id, editing)) return false;
        const stored = if (self.editing) |editing| chart.get(editing).parent else null;
        if (stored) |parent| if (ids.eql(parent, id)) return chart_edit.takes(chart, chart.get(id), self.type);
        return chart_edit.accepts(chart, chart.get(id), self.type);
    }

    /// Type and group, side by side, and what the groups take.
    fn choices(self: *Form, ui: *Ui, theme: *const themes.Theme, offers_: Offers) !void {
        _ = try ui.open(.{ .name = "choices" }, .{ .axis = .row, .width = .{ .grow = 1 }, .gap = ui.px(theme.space.large) });
        const kind_at = std.mem.indexOfScalar(kind.Type, &types, self.type);
        const kinds: dropdowns.Shown = .{ .chosen = kind_at, .options = offers_.types, .placeholder = messages.text("chart.ui.type.choose") };
        try choice(ui, theme, .{ .key = "type", .label = messages.text("chart.ui.type") }, &self.kinds, kinds);
        const unset = messages.text("chart.ui.parent.choose");
        const groups: dropdowns.Shown = .{ .chosen = self.groupAt(offers_), .options = offers_.groups, .placeholder = unset };
        try choice(ui, theme, .{ .key = "parent", .label = messages.text("chart.ui.parent") }, &self.parents, groups);
        try ui.close();
        const hint = messages.text("chart.ui.parent.hint.short");
        try texts.label(ui, theme, .{ .name = "hint" }, hint, .{ .kind = .caption, .width = .{ .grow = 1 } });
    }

    fn groupAt(self: *const Form, offers_: Offers) ?usize {
        const parent = self.parent orelse return null;
        for (offers_.accounts, 0..) |id, index| {
            if (ids.eql(id, parent)) return index;
        }
        return null;
    }

    /// The lists, over the card, while open: a type picked drops a group that does not take it.
    fn popups(self: *Form, ui: *Ui, theme: *const themes.Theme, context: *const Context, offers_: Offers) !void {
        const kinds: dropdowns.Offer = .{ .options = offers_.types, .none = messages.text("chart.ui.type.none") };
        if (try dropdowns.popup(ui, theme, .{ .name = "type_list" }, &self.kinds, kinds)) |index| {
            self.type = types[index];
            const parent = self.parent orelse return;
            if (!self.takes(context, parent)) self.parent = null;
        }
        const groups: dropdowns.Offer = .{ .options = offers_.groups, .none = messages.text("chart.ui.none") };
        if (try dropdowns.popup(ui, theme, .{ .name = "parent_list" }, &self.parents, groups)) |index| self.parent = offers_.accounts[index];
    }

    fn save(self: *Form, context: *Context) !bool {
        const name = std.mem.trim(u8, self.name.slice(), " ");
        const id = self.editing orelse ids.random(context.book.io);
        const spec: chart_edit.CreateSpec = .{ .id = id, .name = name, .type = self.type, .parent = self.parent };
        const book = context.book;
        const scratch = context.scratch;

        const actions = @import("infrastructure/ui/shell/actions.zig");
        const refused = if (self.editing == null)
            try actions.createAccount(book, scratch, spec)
        else
            try actions.changeAccount(book, scratch, spec);
        if (self.wait.hold(context, refused)) return false;
        return self.answered(context, refused);
    }

    fn answered(self: *Form, context: *Context, refused: anytype) !bool {
        if (refused) |found| {
            self.said.set(try context.refusal(found));
            return false;
        }
        self.open = false;
        return true;
    }
};

/// The part of a dropdown and its label.
const Choice = struct { key: []const u8, label: []const u8 };

/// A dropdown under its label, in half the row.
fn choice(ui: *Ui, theme: *const themes.Theme, what: Choice, state: *dropdowns.Dropdown, shown: dropdowns.Shown) !void {
    _ = try ui.open(.{ .name = what.key }, .{ .width = .{ .grow = 1 }, .gap = ui.px(theme.space.small) });
    try texts.label(ui, theme, .{ .name = "label" }, what.label, .{ .kind = .tag });
    _ = try dropdowns.field(ui, theme, .{ .name = "field" }, state, shown);
    try ui.close();
}
