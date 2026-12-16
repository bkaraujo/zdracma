// imports: 15
//! The dialog of an account: new or changed. Name, type and the group it goes under.
const std = @import("std");
const ids = @import("domain/id.zig");
const kind = @import("domain/accounting/kind.zig");
const uis = @import("ui/ui.zig");
const themes = @import("ui/theme.zig");
const editors = @import("ui/widgets/editor.zig");
const buttons = @import("ui/widgets/button.zig");
const pickers = @import("app/screens/account_list.zig");
const contexts = @import("app/screens/context.zig");
const Context = contexts.Context;
const Ui = uis.Ui;
const Id = ids.Id;

pub const Form = struct {
    open: bool = false,
    /// The account changed; null for a new one.
    editing: ?Id = null,
    name: editors.Editor,
    type: kind.Type = .expense,
    parent: ?Id = null,
    list: pickers.List,
    said: contexts.Note = .{},

    pub fn init(gpa: std.mem.Allocator) Form {
        return .{ .name = .init(gpa), .list = .init(gpa) };
    }

    pub fn deinit(self: *Form) void {
        self.name.deinit();
        self.list.deinit();
    }

    /// A new account under `parent`, of its type.
    pub fn create(self: *Form, context: *const Context, parent: ?Id) !void {
        self.* = .{ .name = self.name, .list = self.list, .open = true, .parent = parent };
        self.list.reset();
        try self.name.set("");
        if (parent) |id| self.type = context.chart().get(id).type;
    }

    pub fn change(self: *Form, context: *const Context, id: Id) !void {
        const account = context.chart().get(id);
        self.* = .{ .name = self.name, .list = self.list, .open = true, .editing = id, .type = account.type, .parent = account.parent };
        self.list.reset();
        try self.name.set(account.name);
    }

    /// The dialog over the screen; true when the book changed.
    pub fn build(self: *Form, ui: *Ui, theme: *const themes.Theme, context: *Context) !bool {
        if (!self.open) return false;
        const title = if (self.editing == null) "Nova conta" else "Editar conta";

        const dialogs = @import("ui/widgets/dialog.zig");
        if (try dialogs.begin(ui, theme, .{ .name = "account" }, title, 560)) self.open = false;

        const texts = @import("ui/widgets/text.zig");
        try texts.label(ui, theme, .{ .name = "name_label" }, "Nome", .{ .kind = .tag });

        const fields = @import("ui/widgets/field.zig");
        const typed = try fields.field(ui, theme, .{ .name = "name" }, &self.name, .{ .placeholder = "Ex.: Supermercado" });
        try texts.label(ui, theme, .{ .name = "type_label" }, "Tipo", .{ .kind = .tag });
        try self.types(ui, theme);
        try texts.label(ui, theme, .{ .name = "parent_label" }, "Grupo", .{ .kind = .tag });
        if (try pickers.list(ui, theme, .{ .name = "parent" }, context, &self.list, self.parent)) |chosen| self.parent = chosen;
        try dialogs.said(ui, theme, self.said.text());
        try dialogs.actions(ui, theme);
        if (try buttons.button(ui, theme, .{ .name = "cancel" }, "Cancelar", .{})) self.open = false;
        const saved = try buttons.button(ui, theme, .{ .name = "save" }, "Salvar", .{ .kind = .primary });
        try ui.close();
        try dialogs.end(ui);
        if (!saved and !typed.submitted) return false;
        return self.save(context);
    }

    fn types(self: *Form, ui: *Ui, theme: *const themes.Theme) !void {
        const groups = [_][]const kind.Type{ &.{ .bank, .cash, .credit, .broker }, &.{ .asset, .liability, .equity, .income, .expense } };

        const names = @import("app/screens/names.zig");
        for (groups, 0..) |group, index| {
            _ = try ui.open(.{ .index = index }, .{ .axis = .row, .gap = ui.px(theme.space.small) });
            for (group) |each| {
                const kind_: buttons.Kind = if (self.type == each) .primary else .secondary;
                const text = names.types.get(each);
                if (try buttons.button(ui, theme, .{ .name = @tagName(each) }, text, .{ .kind = kind_ })) self.type = each;
            }
            try ui.close();
        }
    }

    fn save(self: *Form, context: *Context) !bool {
        const name = std.mem.trim(u8, self.name.slice(), " ");
        const id = self.editing orelse ids.random(context.book.io);

        const chart_edit = @import("domain/accounting/chart_edit.zig");
        const spec: chart_edit.CreateSpec = .{ .id = id, .name = name, .type = self.type, .parent = self.parent };
        const book = context.book;
        const scratch = context.scratch;

        const actions = @import("app/actions.zig");
        const refused = if (self.editing == null) try actions.createAccount(book, scratch, spec) else try actions.changeAccount(book, scratch, spec);
        if (refused) |found| {
            self.said.set(try context.refusal(found));
            return false;
        }
        self.open = false;
        return true;
    }
};
