// imports: 17
//! The review of a document read on Importação: the file and what it is, the account it goes into, whether its lines
//! add up to the total it declares, each line with where it goes and whether it is imported, and the foot with how
//! many lines go and the button that writes them. Nothing is written before that button.
const std = @import("std");

const documents = @import("domain/importing/document.zig");
const Document = documents.Document;
const reviews = @import("domain/importing/review.zig");
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const Theme = themes.Theme;
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const buttons = @import("infrastructure/ui/widgets/button.zig");
const cards = @import("infrastructure/ui/widgets/card.zig");
const lists = @import("infrastructure/ui/widgets/list.zig");
const tables = @import("infrastructure/ui/widgets/table.zig");
const texts = @import("infrastructure/ui/widgets/text.zig");

/// What is done with a line: imported or not, and into which category.
pub const Choice = struct { include: bool, category: ?Id };

/// The account chosen, the review of the lines into it and what is done with each.
pub const Chosen = struct { account: Id, review: reviews.Review, choices: []Choice };

/// A line pressed, still to be imported: what it is and the choice to change.
pub const Line = struct { line: reviews.Line, choice: *Choice };

/// What was pressed on the review.
pub const Pressed = union(enum) { none, change, import: Chosen, account: Id, line: Line };

/// What the review shows: the document, its file and the account chosen, when one is.
pub const Shown = struct {
    document: Document,
    file: []const u8,
    chosen: ?Chosen,
    accept: *bool,
};

const columns = [_]tables.Column{
    .{ .title = "Data", .width = .{ .fixed = 120 } },
    .{ .title = "Lançamento no banco" },
    .{ .title = "Categoria" },
    .{ .title = "Situação", .width = .{ .fixed = 130 } },
    .{ .title = "Valor", .width = .{ .fixed = 130 }, .alignment = .right },
};

pub fn issuerName(issuer: documents.Issuer) []const u8 {
    return switch (issuer) {
        .btg => "BTG",
        .sicoob => "Sicoob",
        .santander => "Santander",
        .flash => "Flash",
    };
}

// parameters: 5
pub fn build(ui: *Ui, theme: *const Theme, context: *Context, shown: Shown, scroll: *lists.Scroll) !Pressed {
    _ = try ui.open(.{ .name = "review" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = ui.px(theme.space.large) });
    var pressed = try head(ui, theme, context, shown);
    _ = try ui.open(.{ .name = "setup" }, .{ .axis = .row, .width = .{ .grow = 1 }, .gap = ui.px(theme.space.large) });
    if (try destination(ui, theme, context, shown)) |id| pressed = .{ .account = id };
    try total(ui, theme, context, shown);
    try ui.close();
    if (shown.chosen) |chosen| {
        if (try table(ui, theme, context, chosen, scroll)) |line| pressed = .{ .line = line };
        if (try foot(ui, theme, context, chosen)) pressed = .{ .import = chosen };
    }
    try ui.close();
    return pressed;
}

/// The file, what it is, and Trocar arquivo.
fn head(ui: *Ui, theme: *const Theme, context: *Context, shown: Shown) !Pressed {
    try cards.begin(ui, theme, .{ .name = "file" }, .{ .axis = .row });
    _ = try ui.open(.{ .name = "names" }, .{ .width = .{ .grow = 1 } });
    try texts.label(ui, theme, .{ .name = "name" }, shown.file, .{ .kind = .strong, .width = .{ .grow = 1 } });
    try texts.label(ui, theme, .{ .name = "what" }, try describe(context, shown.document), .{ .kind = .caption, .width = .{ .grow = 1 } });
    try ui.close();
    const changed = try buttons.button(ui, theme, .{ .name = "change" }, "Trocar arquivo", .{});
    try cards.end(ui);
    return if (changed) .change else .none;
}

/// "Santander · Fatura de cartão · final 4821 · 08/11/2026 a 07/12/2026".
fn describe(context: *Context, document: Document) ![]const u8 {
    const what = if (document.kind == .invoice) "Fatura de cartão" else "Extrato";
    const from = try contexts.day(context.scratch, document.from);
    const to = try contexts.day(context.scratch, document.to);
    const name = issuerName(document.issuer);
    const digits = document.account orelse return std.fmt.allocPrint(context.scratch, "{s} · {s} · {s} a {s}", .{ name, what, from, to });
    return std.fmt.allocPrint(context.scratch, "{s} · {s} · final {s} · {s} a {s}", .{ name, what, &digits, from, to });
}

/// The accounts the document may go into; the one pressed.
fn destination(ui: *Ui, theme: *const Theme, context: *Context, shown: Shown) !?Id {
    const ledger = context.book.ledger();
    try cards.begin(ui, theme, .{ .name = "account" }, .{});
    try texts.label(ui, theme, .{ .name = "label" }, "Conta de destino", .{ .kind = .caption, .width = .{ .grow = 1 } });
    _ = try ui.open(.{ .name = "accounts" }, .{ .axis = .row, .width = .{ .grow = 1 }, .gap = ui.px(theme.space.small) });
    const account = accountOf(shown);
    var picked: ?Id = null;

    const cycles = @import("domain/importing/cycle.zig");

    const forms = @import("infrastructure/ui/screens/dialog/project_form.zig");
    for (try reviews.accounts(ledger, context.scratch), 0..) |id, index| {
        if (!cycles.fits(ledger.chart.get(id), shown.document)) continue;
        const kind: buttons.Kind = if (forms.same(account, id)) .primary else .secondary;
        if (try buttons.button(ui, theme, .{ .index = index }, context.name(id), .{ .kind = kind, .dense = true })) picked = id;
    }
    try ui.close();
    if (account == null) try texts.label(ui, theme, .{ .name = "none" }, "Escolha a conta do documento.", .{ .kind = .muted });
    try cards.end(ui);
    return picked;
}

fn accountOf(shown: Shown) ?Id {
    const chosen = shown.chosen orelse return null;
    return chosen.account;
}

/// Whether the lines add up to the total declared; when not, importing anyway is a choice.
fn total(ui: *Ui, theme: *const Theme, context: *Context, shown: Shown) !void {
    const document = shown.document;
    const same = document.declared.eql(document.total());
    try cards.begin(ui, theme, .{ .name = "total" }, .{ .width = .{ .fixed = ui.px(420) } });

    const badges = @import("infrastructure/ui/widgets/badge.zig");
    if (same) {
        try badges.badge(ui, theme, .{ .name = "state" }, "Total confere", .positive);
    } else try badges.badge(ui, theme, .{ .name = "state" }, "Total não confere", .warning);
    const amounts = .{ try context.amount(document.declared), try context.amount(document.total()) };
    const text = try std.fmt.allocPrint(context.scratch, "Documento {s} · linhas {s}", amounts);
    try texts.label(ui, theme, .{ .name = "amounts" }, text, .{ .kind = .caption, .width = .{ .grow = 1 } });
    if (!same) _ = try buttons.checkbox(ui, theme, .{ .name = "accept" }, shown.accept, "Importar mesmo assim");
    try texts.label(ui, theme, .{ .name = "note" }, "Nada é gravado antes de você importar.", .{ .kind = .caption, .width = .{ .grow = 1 } });
    try cards.end(ui);
}

/// The lines the search finds; the one clicked, when it is still to be imported.
fn table(ui: *Ui, theme: *const Theme, context: *Context, chosen: Chosen, scroll: *lists.Scroll) !?Line {
    var found: std.ArrayList(usize) = .empty;
    for (chosen.review.lines, 0..) |line, index| {
        if (context.matches(line.parsed.name)) try found.append(context.scratch, index);
    }
    var clicked: ?Line = null;
    const range = try tables.begin(ui, theme, .{ .name = "lines" }, &columns, scroll, found.items.len);
    for (found.items[range.first..range.end], range.first..) |index, row| {
        const line = chosen.review.lines[index];
        const pressed = (try tables.row(ui, theme, row, false)).clicked;
        if (pressed and line.status == .new) clicked = .{ .line = line, .choice = &chosen.choices[index] };
        try cells(ui, theme, context, line, chosen.choices[index]);
        try tables.endRow(ui);
    }
    try tables.end(ui);
    return clicked;
}

fn cells(ui: *Ui, theme: *const Theme, context: *Context, line: reviews.Line, choice: Choice) !void {
    const p = theme.palette;
    try tables.cell(ui, theme, &columns, 0, try contexts.day(context.scratch, line.parsed.date));
    try tables.cell(ui, theme, &columns, 1, line.parsed.name);
    const category = if (choice.category) |id| context.name(id) else "Escolha…";
    try tables.coloredCell(ui, theme, &columns, 2, category, if (choice.category == null) p.muted else p.text);
    const state = situation(line.status, choice.include);
    try tables.coloredCell(ui, theme, &columns, 3, state, if (line.status == .new and choice.include) p.positive else p.muted);
    const color = if (line.parsed.amount.isPositive()) p.positive else p.text;
    try tables.coloredCell(ui, theme, &columns, 4, try context.amount(line.parsed.amount), color);
}

pub fn situation(status: reviews.Status, include: bool) []const u8 {
    return switch (status) {
        .duplicate => "Já no livro",
        .closed => "Mês fechado",
        .new => if (include) "Importar" else "Ignorar",
    };
}

/// How many lines go and their total, how many are in the book already; Importar, true when pressed.
fn foot(ui: *Ui, theme: *const Theme, context: *Context, chosen: Chosen) !bool {
    var count: usize = 0;

    const money = @import("domain/shared/money.zig");
    const Money = money.Money;
    var sum: Money = .zero;
    var seen: usize = 0;
    for (chosen.review.lines, chosen.choices) |line, choice| {
        seen += @intFromBool(line.status == .duplicate);
        if (line.status != .new or !choice.include) continue;
        count += 1;
        sum = sum.plus(line.parsed.amount);
    }
    _ = try ui.open(.{ .name = "foot" }, .{ .axis = .row, .width = .{ .grow = 1 }, .cross = .center, .gap = ui.px(theme.space.medium) });
    const values = .{ count, try context.amount(sum), seen };
    const text = try std.fmt.allocPrint(context.scratch, "{d} linhas a importar · total {s} · {d} já no livro", values);
    try texts.label(ui, theme, .{ .name = "count" }, text, .{ .kind = .muted, .width = .{ .grow = 1 } });
    const title = try std.fmt.allocPrint(context.scratch, "Importar {d} linhas", .{count});
    const pressed = try buttons.button(ui, theme, .{ .name = "import" }, title, .{ .kind = .primary });
    try ui.close();
    return pressed;
}
