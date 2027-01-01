//! The functions of `screens/form/prefixes`; the types name the ones that are their methods.
const std = @import("std");

const importing = @import("application/importing.zig");
const Prefix = importing.Prefix;
const messages = @import("domain/shared.zig").messages;
const Context = @import("infrastructure/ui/screens/context.zig").Context;
const types = @import("infrastructure/ui/screens/form/prefixes/types.zig");
const Prefixes = types.Prefixes;
const Theme = @import("infrastructure/ui/toolkit.zig").theme.Theme;
const Ui = @import("infrastructure/ui/toolkit.zig").ui.Ui;
const tables = @import("infrastructure/ui/widgets.zig").table;
const texts = @import("infrastructure/ui/widgets.zig").text;

/// The columns of the table, by the indexes `row` uses.
const columns = [_]tables.Column{
    .{ .title = messages.text("importing.ui.prefix"), .width = .{ .grow = 20 } },
    .{ .title = messages.text("importing.ui.description"), .width = .{ .grow = 20 } },
    .{ .title = messages.text("importing.ui.category"), .width = .{ .grow = 24 } },
    .{ .title = messages.text("importing.ui.annotation"), .width = .{ .grow = 21 } },
    .{ .title = messages.text("importing.ui.uses"), .width = .{ .fixed = 60 }, .alignment = .right },
    .{ .title = messages.text("importing.ui.actions"), .width = .{ .fixed = 90 }, .alignment = .right },
};

/// What the list says under it, a sentence a line.
const hints = [_][]const u8{
    messages.text("importing.ui.prefixes.hint"),
    messages.text("importing.ui.prefixes.hint.longest"),
    messages.text("importing.ui.prefixes.hint.review"),
};

pub fn init(gpa: std.mem.Allocator) Prefixes {
    return .{ .form = .init(gpa) };
}

pub fn deinit(self: *Prefixes) void {
    self.form.deinit();
}

pub fn build(self: *Prefixes, ui: *Ui, theme: *const Theme, context: *Context) !void {
    const buttons = @import("infrastructure/ui/widgets.zig").button;
    _ = try ui.open(.{ .name = "prefixes" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = ui.px(theme.space.large) });
    _ = try ui.open(.{ .name = "tools" }, .{ .axis = .row, .width = .{ .grow = 1 }, .justify = .end });
    const new = messages.text("importing.ui.prefix.new");
    if (try buttons.button(ui, theme, .{ .name = "new" }, new, .{ .kind = .primary })) try self.form.create();
    try ui.close();
    const use_case: importing.ImportingUseCase = .{ .ledger = context.ledger() };
    const found = try use_case.prefixes(context.scratch, context.search);
    if (found.len == 0) try none(ui, theme, context) else try table(self, ui, theme, context, found);
    _ = try ui.open(.{ .name = "hints" }, .{ .width = .{ .grow = 1 } });
    for (hints, 0..) |hint, index| try texts.label(ui, theme, .{ .index = index }, hint, .{ .kind = .caption, .width = .{ .grow = 1 } });
    try ui.close();
    try ui.close();
}

pub fn overlays(self: *Prefixes, ui: *Ui, theme: *const Theme, context: *Context) !void {
    try self.form.build(ui, theme, context);
    try self.removal.build(ui, theme, context);
}

fn table(self: *Prefixes, ui: *Ui, theme: *const Theme, context: *Context, found: []const Prefix) !void {
    const range = try tables.begin(ui, theme, .{ .name = "table" }, &columns, &self.scroll, found.len);
    for (found[range.first..range.end], range.first..) |each, index| {
        _ = try tables.row(ui, theme, index, false);
        try row(self, ui, theme, context, each);
        try tables.endRow(ui);
    }
    try tables.end(ui);
}

pub fn row(self: *Prefixes, ui: *Ui, theme: *const Theme, context: *Context, shown: Prefix) !void {
    try tables.cell(ui, theme, &columns, 0, shown.prefix);
    try filled(ui, theme, 1, shown.description);
    try filled(ui, theme, 2, if (shown.category == null) null else shown.category_name);
    try filled(ui, theme, 3, shown.note);
    try tables.cell(ui, theme, &columns, 4, try std.fmt.allocPrint(context.scratch, "{d}", .{shown.uses}));

    const icons = @import("infrastructure/ui/widgets.zig").icon;
    const gap = ui.px(theme.space.small);
    _ = try ui.open(.{ .index = 5 }, .{ .axis = .row, .width = columns[5].size(ui), .justify = .end, .cross = .center, .gap = gap });
    if (try icons.button(ui, theme, .{ .name = "edit" }, .edit)) try self.form.change(shown);
    if (try icons.button(ui, theme, .{ .name = "delete" }, .delete)) self.removal.ask(shown.id);
    try ui.close();
}

/// A cell of what the prefix may not fill: a dash, muted, when it does not.
fn filled(ui: *Ui, theme: *const Theme, index: usize, text: ?[]const u8) !void {
    try tables.coloredCell(ui, theme, &columns, index, text orelse "—", if (text == null) theme.palette.muted else theme.palette.text);
}

/// In the place of the table: no prefix has the search, or there is none yet.
fn none(ui: *Ui, theme: *const Theme, context: *const Context) !void {
    const searching = context.search.len > 0;
    const text = if (searching) messages.text("importing.ui.prefixes.none") else messages.text("importing.ui.prefixes.empty");
    _ = try ui.open(.{ .name = "none" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 } });
    try texts.label(ui, theme, .{ .name = "text" }, text, .{ .kind = .muted, .width = .{ .grow = 1 } });
    try ui.close();
}
