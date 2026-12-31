// imports: 13
//! The dialog of a prefix of the import: new or changed. The prefix, then what it gives to a line whose name starts with
//! it: the description, the category (a dropdown with a filter, whose first option is none) and the note, one of them at
//! least.
const std = @import("std");

const Prefix = @import("application/usecases/importing_use_case.zig").Prefix;
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const messages = @import("domain/shared/messages.zig");
const Refusal = @import("domain/shared/refusal.zig").Refusal;
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const reviewing = @import("infrastructure/ui/screens/form/importing_review.zig");
const waits = @import("infrastructure/ui/screens/wait.zig");
const Theme = @import("infrastructure/ui/toolkit/theme.zig").Theme;
const Ui = @import("infrastructure/ui/toolkit/ui.zig").Ui;
const dropdowns = @import("infrastructure/ui/widgets/dropdown.zig");
const editors = @import("infrastructure/ui/widgets/editor.zig");
const texts = @import("infrastructure/ui/widgets/text.zig");

/// The dialog between frames; `category` is the one chosen, null for none.
pub const Form = struct {
    open: bool = false,
    /// The prefix changed; null for a new one.
    editing: ?Id = null,
    prefix: editors.Editor,
    description: editors.Editor,
    note: editors.Editor,
    category: ?Id = null,
    categories: dropdowns.Dropdown,
    wait: waits.Wait = .{},
    said: contexts.Note = .{},

    pub fn init(gpa: std.mem.Allocator) Form {
        return .{ .prefix = .init(gpa), .description = .init(gpa), .note = .init(gpa), .categories = .init(gpa) };
    }

    pub fn deinit(self: *Form) void {
        self.prefix.deinit();
        self.description.deinit();
        self.note.deinit();
        self.categories.deinit();
    }

    pub fn create(self: *Form) !void {
        try self.reopen(null, .{ "", "", "" });
    }

    pub fn change(self: *Form, stored: Prefix) !void {
        try self.reopen(stored.id, .{ stored.prefix, stored.description orelse "", stored.note orelse "" });
        self.category = stored.category;
    }

    /// Open, with the prefix, the description and the note of `values` in the fields.
    fn reopen(self: *Form, editing: ?Id, values: [3][]const u8) !void {
        self.open = true;
        self.editing = editing;
        self.category = null;
        self.wait = .{};
        self.said = .{};
        self.categories.reset();
        try self.prefix.set(values[0]);
        try self.description.set(values[1]);
        try self.note.set(values[2]);
    }

    /// The dialog over the screen.
    pub fn build(self: *Form, ui: *Ui, theme: *const Theme, context: *Context) !void {
        if (!self.open) return;
        const title = if (self.editing == null) messages.text("importing.ui.prefix.new") else messages.text("importing.ui.prefix.edit");
        _ = dropdowns.dismiss(ui, &self.categories);

        const dialogs = @import("infrastructure/ui/widgets/dialog.zig");
        if (try dialogs.begin(ui, theme, .{ .name = "prefix" }, title, 560)) self.open = false;
        const offered = try self.offers(context);
        const submitted = try self.typed(ui, theme, offered);
        try dialogs.foot(ui);
        try dialogs.said(ui, theme, self.said.shown(ui.input.edits));
        try dialogs.actions(ui, theme);

        const buttons = @import("infrastructure/ui/widgets/button.zig");
        if (try buttons.button(ui, theme, .{ .name = "cancel" }, messages.text("ui.common.cancel"), .{})) self.open = false;
        const saved = try buttons.button(ui, theme, .{ .name = "save" }, messages.text("ui.common.save"), .{ .kind = .primary });
        try ui.close();
        try dialogs.above(ui);
        const offer: dropdowns.Offer = .{ .options = offered.options, .none = messages.text("chart.ui.none") };
        if (try dropdowns.popup(ui, theme, .{ .name = "category_list" }, &self.categories, offer)) |index| {
            self.category = if (index == 0) null else offered.ids[index];
        }
        try dialogs.close(ui);
        if (self.wait.take(context)) |answer| return self.answered(context, answer.refusal);
        if (saved or submitted) try self.save(context);
    }

    /// The fields; true when one was submitted.
    fn typed(self: *Form, ui: *Ui, theme: *const Theme, offered: reviewing.Offered) !bool {
        const optional = messages.text("importing.ui.optional");
        const example = messages.text("importing.ui.prefix.example");
        const prefix = try field(ui, theme, .{ .key = "prefix", .label = messages.text("importing.ui.prefix"), .hint = example }, &self.prefix);
        _ = try ui.open(.{ .name = "hints" }, .{ .width = .{ .grow = 1 } });
        const hint = messages.text("importing.ui.prefix.hint");
        try texts.label(ui, theme, .{ .name = "hint" }, hint, .{ .kind = .caption, .width = .{ .grow = 1 } });
        const fill = messages.text("importing.ui.prefix.hint.fill");
        try texts.label(ui, theme, .{ .name = "fill" }, fill, .{ .kind = .caption, .width = .{ .grow = 1 } });
        try ui.close();
        const what: What = .{ .key = "description", .label = messages.text("importing.ui.description"), .hint = optional };
        const description = try field(ui, theme, what, &self.description);

        try begin(ui, theme, .{ .key = "category", .label = messages.text("importing.ui.category"), .hint = optional });
        const chosen = if (self.category) |id| reviewing.placeOf(offered.ids, id) else null;
        const shown: dropdowns.Shown = .{ .chosen = chosen, .options = offered.options, .placeholder = optional };
        _ = try dropdowns.field(ui, theme, .{ .name = "field" }, &self.categories, shown);
        try ui.close();
        const note = try field(ui, theme, .{ .key = "note", .label = messages.text("importing.ui.annotation"), .hint = optional }, &self.note);
        return prefix or description or note;
    }

    /// The categories to pick from after none, whose id is of no account; the one the prefix has stays even inactive.
    fn offers(self: *const Form, context: *const Context) !reviewing.Offered {
        const found = try reviewing.categories(context);
        var all: std.ArrayList(Id) = .empty;
        var options: std.ArrayList(dropdowns.Option) = .empty;
        try all.append(context.scratch, @splat(0));
        try options.append(context.scratch, .{ .text = messages.text("importing.ui.category.none") });
        try all.appendSlice(context.scratch, found.ids);
        try options.appendSlice(context.scratch, found.options);
        const chosen = self.category orelse return .{ .ids = all.items, .options = options.items };
        if (reviewing.placeOf(all.items, chosen) == null) {
            const entries = @import("application/usecases/entries_use_case.zig");
            const names: entries.EntriesUseCase = .{ .ledger = context.ledger() };
            try all.append(context.scratch, chosen);
            try options.append(context.scratch, .{ .text = try names.path(context.scratch, chosen) });
        }
        return .{ .ids = all.items, .options = options.items };
    }

    fn save(self: *Form, context: *Context) !void {
        const Spec = @import("domain/importing/rule.zig").Spec;
        const spec: Spec = .{
            .id = self.editing orelse ids.random(context.book.io),
            .prefix = self.prefix.slice(),
            .category = self.category,
            .description = self.description.slice(),
            .note = self.note.slice(),
        };

        const actions = @import("infrastructure/ui/shell/actions.zig");
        const refused = try actions.saveRule(context.book, context.scratch, spec, self.editing == null);
        if (self.wait.hold(context, refused)) return;
        try self.answered(context, refused);
    }

    fn answered(self: *Form, context: *Context, refused: ?Refusal) !void {
        if (refused) |found| return self.said.set(try context.refusal(found));
        self.open = false;
    }
};

/// A field of the form: its key, the label over it and what it says while blank.
const What = struct { key: []const u8, label: []const u8, hint: []const u8 };

/// Opens the part of a field, with its label.
fn begin(ui: *Ui, theme: *const Theme, what: What) !void {
    _ = try ui.open(.{ .name = what.key }, .{ .width = .{ .grow = 1 }, .gap = ui.px(theme.space.small) });
    try texts.label(ui, theme, .{ .name = "label" }, what.label, .{ .kind = .tag });
}

/// A field to type in, under its label; true when submitted.
fn field(ui: *Ui, theme: *const Theme, what: What, editor: *editors.Editor) !bool {
    const fields = @import("infrastructure/ui/widgets/field.zig");
    try begin(ui, theme, what);
    const state = try fields.field(ui, theme, .{ .name = "field" }, editor, .{ .placeholder = what.hint });
    try ui.close();
    return state.submitted;
}
