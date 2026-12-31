// imports: 14
//! The review of a document read on Importação: the file and what it is, the account it goes into, whether its lines
//! add up to the total it declares, each line with where it goes and whether it is imported, and the foot with how
//! many lines go and the button that writes them. Nothing is written before that button.
const std = @import("std");

const documents = @import("domain/importing.zig").document;
const Document = documents.Document;
const reviews = @import("domain/importing.zig").review;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const messages = @import("domain/shared.zig").messages;
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const Theme = themes.Theme;
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const buttons = @import("infrastructure/ui/widgets/button.zig");
const cards = @import("infrastructure/ui/widgets/card.zig");
const dropdowns = @import("infrastructure/ui/widgets/dropdown.zig");
const editors = @import("infrastructure/ui/widgets/editor.zig");
const lists = @import("infrastructure/ui/widgets/list.zig");
const tables = @import("infrastructure/ui/widgets/table.zig");
const texts = @import("infrastructure/ui/widgets/text.zig");

/// What is done with a line: imported or not, and into which category.
pub const Choice = struct { include: bool, category: ?Id };

/// The account chosen, the review of the lines into it and what is done with each.
pub const Chosen = struct { account: Id, review: reviews.Review, choices: []Choice };

/// What is typed and chosen on the lines themselves: each line's description, and the list of categories of the line
/// whose field is open.
pub const Edits = struct {
    descriptions: []editors.Editor = &.{},
    category: dropdowns.Dropdown,
    /// The line (its place in the review) whose list is open.
    open: usize = 0,
};

/// What was pressed on the review.
pub const Pressed = union(enum) { none, change, import: Chosen, account: Id };

/// What the review shows: the document, its file and the account chosen, when one is.
pub const Shown = struct {
    document: Document,
    file: []const u8,
    chosen: ?Chosen,
    accept: *bool,
    edits: *Edits,
};

/// The columns of the lines, by the indexes `cells` uses; the first, untitled, has the box that includes the line.
const columns = [_]tables.Column{
    .{ .title = "", .width = .{ .fixed = 36 } },
    .{ .title = messages.text("importing.ui.day"), .width = .{ .fixed = 100 } },
    .{ .title = messages.text("importing.ui.name"), .width = .{ .grow = 150 } },
    .{ .title = messages.text("importing.ui.description"), .width = .{ .grow = 150 } },
    .{ .title = messages.text("importing.ui.category"), .width = .{ .upto = .{ .most = 260, .weight = 220 } } },
    .{ .title = messages.text("importing.ui.situation"), .width = .{ .upto = .{ .most = 110, .weight = 110 } } },
    .{ .title = messages.text("importing.ui.amount"), .width = .{ .upto = .{ .most = 110, .weight = 110 } }, .alignment = .right },
};

pub fn issuerName(issuer: documents.Issuer) []const u8 {
    return switch (issuer) {
        .btg => messages.text("importing.ui.issuer.btg"),
        .sicoob => messages.text("importing.ui.issuer.sicoob"),
        .santander => messages.text("importing.ui.issuer.santander"),
        .flash => messages.text("importing.ui.issuer.flash"),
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
        const offered = try categories(context);
        try table(ui, theme, context, .{ .chosen = chosen, .edits = shown.edits, .offered = offered }, scroll);
        switch (try foot(ui, theme, context, chosen)) {
            .none => {},
            .cancel => pressed = .change,
            .import => pressed = .{ .import = chosen },
        }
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
    const changed = try buttons.button(ui, theme, .{ .name = "change" }, messages.text("importing.ui.change_file"), .{});
    try cards.end(ui);
    return if (changed) .change else .none;
}

/// "Santander · Fatura de cartão · final 4821 · 08/11/2026 a 07/12/2026".
fn describe(context: *Context, document: Document) ![]const u8 {
    const what = if (document.kind == .invoice) messages.text("importing.ui.invoice") else messages.text("importing.ui.statement");
    const from = try contexts.day(context.scratch, document.from);
    const to = try contexts.day(context.scratch, document.to);
    const name = issuerName(document.issuer);
    const digits = document.account orelse return messages.fill(context.scratch, "importing.ui.described", &.{
        .{ .name = "issuer", .value = .{ .text = name } },
        .{ .name = "what", .value = .{ .text = what } },
        .{ .name = "from", .value = .{ .text = from } },
        .{ .name = "to", .value = .{ .text = to } },
    });
    return messages.fill(context.scratch, "importing.ui.described.digits", &.{
        .{ .name = "issuer", .value = .{ .text = name } },
        .{ .name = "what", .value = .{ .text = what } },
        .{ .name = "digits", .value = .{ .text = &digits } },
        .{ .name = "from", .value = .{ .text = from } },
        .{ .name = "to", .value = .{ .text = to } },
    });
}

/// The accounts the document may go into; the one pressed.
fn destination(ui: *Ui, theme: *const Theme, context: *Context, shown: Shown) !?Id {
    const ledger = context.book.ledger();
    try cards.begin(ui, theme, .{ .name = "account" }, .{ .width = .{ .grow = 45 } });
    try texts.label(ui, theme, .{ .name = "label" }, messages.text("importing.ui.destination"), .{ .kind = .caption, .width = .{ .grow = 1 } });
    const frame = try ui.open(.{ .name = "accounts" }, .{ .width = .{ .grow = 1 }, .gap = ui.px(theme.space.small) });
    const room = if (ui.rectOf(frame)) |rect| rect.w else std.math.maxInt(i32);
    if (ui.rectOf(frame) == null) ui.unmeasured = true;
    const account = accountOf(shown);
    var picked: ?Id = null;

    const cycles = @import("domain/importing.zig").review.cycle;

    const forms = @import("infrastructure/ui/screens/dialog/project_form.zig");
    var fitting: Fitting = .{ .room = room, .gap = ui.px(theme.space.small) };
    try fitting.begin(ui);
    for (try reviews.accounts(ledger, context.scratch), 0..) |id, index| {
        if (!cycles.fits(ledger.chart.get(id), shown.document)) continue;
        const kind: buttons.Kind = if (forms.same(account, id)) .primary else .secondary;
        const wide = (try ui.measure(context.name(id), texts.styleOf(ui, theme, .body)))[0] + 2 * ui.px(theme.space.medium);
        try fitting.place(ui, wide);
        if (try buttons.button(ui, theme, .{ .index = index }, context.name(id), .{ .kind = kind, .dense = true })) picked = id;
    }
    try ui.close();
    try ui.close();
    if (account == null) try texts.label(ui, theme, .{ .name = "none" }, messages.text("importing.ui.destination.choose"), .{ .kind = .muted });
    try cards.end(ui);
    return picked;
}

/// Rows of parts side by side, in a column of `room` pixels: what does not fit the row goes to the next.
pub const Fitting = struct {
    room: i32,
    gap: i32,
    used: i32 = 0,
    row: usize = 0,

    pub fn begin(self: *const Fitting, ui: *Ui) !void {
        _ = try ui.open(.{ .index = self.row }, .{ .axis = .row, .width = .{ .grow = 1 }, .gap = self.gap });
    }

    /// Makes room for a part `wide` pixels wide, in the row open or in another.
    pub fn place(self: *Fitting, ui: *Ui, wide: i32) !void {
        if (self.used > 0 and self.used + wide > self.room) {
            try ui.close();
            self.row += 1;
            self.used = 0;
            try self.begin(ui);
        }
        self.used += wide + self.gap;
    }
};

fn accountOf(shown: Shown) ?Id {
    const chosen = shown.chosen orelse return null;
    return chosen.account;
}

/// Whether the lines add up to the total declared; when not, importing anyway is a choice.
fn total(ui: *Ui, theme: *const Theme, context: *Context, shown: Shown) !void {
    const document = shown.document;
    const same = document.declared.eql(document.total());
    try cards.begin(ui, theme, .{ .name = "total" }, .{ .width = .{ .upto = .{ .most = ui.px(420), .weight = 55 } } });

    const badges = @import("infrastructure/ui/widgets/badge.zig");
    if (same) {
        try badges.badge(ui, theme, .{ .name = "state" }, messages.text("importing.ui.matches"), .positive);
    } else try badges.badge(ui, theme, .{ .name = "state" }, messages.text("importing.ui.differs"), .warning);
    const text = try messages.fill(context.scratch, "importing.ui.totals", &.{
        .{ .name = "declared", .value = .{ .text = try context.amount(document.declared) } },
        .{ .name = "total", .value = .{ .text = try context.amount(document.total()) } },
    });
    try texts.label(ui, theme, .{ .name = "amounts" }, text, .{ .kind = .caption, .width = .{ .grow = 1 } });
    if (!same) _ = try buttons.checkbox(ui, theme, .{ .name = "accept" }, shown.accept, messages.text("importing.ui.accept"));
    try texts.label(ui, theme, .{ .name = "note" }, messages.text("importing.ui.note"), .{ .kind = .caption, .width = .{ .grow = 1 } });
    try cards.end(ui);
}

/// The accounts of income and expense without subaccounts that are not frozen, in the order of the chart, and their
/// paths as options of a list.
pub const Offered = struct { ids: []const Id, options: []const dropdowns.Option };

pub fn categories(context: *const Context) !Offered {
    const chart = context.chart();
    var found: std.ArrayList(Id) = .empty;
    var options: std.ArrayList(dropdowns.Option) = .empty;

    const kinds = @import("domain/ledger.zig").kind;
    const entries = @import("application/usecases/entries_use_case.zig");
    const names: entries.EntriesUseCase = .{ .ledger = context.book.ledger() };
    for (try chart.rootIds(context.scratch)) |root| {
        if (!kinds.flags(chart.get(root).type).evolution) continue;
        for ((try chart.subtree(context.scratch, root))[1..]) |id| {
            if (chart.hasChildren(id) or chart.frozen(id)) continue;
            try found.append(context.scratch, id);
            try options.append(context.scratch, .{ .text = try names.path(context.scratch, id) });
        }
    }
    return .{ .ids = found.items, .options = options.items };
}

/// What the table shows and changes: the lines with their choices, what is typed on them and the categories offered.
const Lines = struct { chosen: Chosen, edits: *Edits, offered: Offered };

/// The lines the search finds, each with its box, description and category.
fn table(ui: *Ui, theme: *const Theme, context: *Context, lines: Lines, scroll: *lists.Scroll) !void {
    const chosen = lines.chosen;
    var found: std.ArrayList(usize) = .empty;
    for (chosen.review.lines, lines.edits.descriptions, 0..) |line, *typed, index| {
        if (context.matches(line.parsed.name) or context.matches(typed.slice())) try found.append(context.scratch, index);
    }
    // Room for the note of a prefix under the description, and for where the category comes from under it.
    const height = ui.px(theme.row + 28);
    const range = try tables.tall(ui, theme, .{ .name = "lines" }, &columns, scroll, .{ .count = found.items.len, .height = height });
    for (found.items[range.first..range.end], range.first..) |index, row| {
        _ = try tables.rowOf(ui, theme, row, false, height);
        try cells(ui, theme, context, lines, index);
        try tables.endRow(ui);
    }
    try tables.end(ui);
}

fn cells(ui: *Ui, theme: *const Theme, context: *Context, lines: Lines, index: usize) !void {
    const p = theme.palette;
    const line = lines.chosen.review.lines[index];
    const choice = &lines.chosen.choices[index];
    const fresh = line.status == .new;
    const note = if (line.note()) |text|
        try messages.fill(context.scratch, "importing.ui.note_of", &.{.{ .name = "note", .value = .{ .text = text } }})
    else
        "";
    const source = try sourceOf(context, line, choice.category);
    // With one of them both have their place, so the two fields of the row stay side by side.
    const small = note.len > 0 or source.len > 0;

    _ = try ui.open(.{ .index = 0 }, .{ .width = columns[0].size(ui) });
    if (fresh) _ = try buttons.checkbox(ui, theme, .{ .name = "include" }, &choice.include, "");
    try ui.close();
    try tables.cell(ui, theme, &columns, 1, try contexts.day(context.scratch, line.parsed.date));
    try tables.cell(ui, theme, &columns, 2, line.parsed.name);

    _ = try ui.open(.{ .index = 3 }, .{ .width = columns[3].size(ui), .gap = ui.px(2) });
    if (fresh) {
        const fields = @import("infrastructure/ui/widgets/field.zig");
        const options: fields.Options = .{ .placeholder = messages.text("importing.ui.description.optional"), .width = .{ .grow = 1 } };
        _ = try fields.field(ui, theme, .{ .name = "description" }, &lines.edits.descriptions[index], options);
        if (small) try under(ui, theme, note);
    }
    try ui.close();

    _ = try ui.open(.{ .index = 4 }, .{ .width = columns[4].size(ui), .gap = ui.px(2) });
    if (fresh) {
        try category(ui, theme, lines, index);
        if (small) try under(ui, theme, source);
    }
    try ui.close();

    const state = situation(line.status);
    try tables.coloredCell(ui, theme, &columns, 5, state, if (fresh) p.positive else p.muted);
    const color = if (line.parsed.amount.isPositive()) p.positive else p.text;
    try tables.coloredCell(ui, theme, &columns, 6, try context.amount(line.parsed.amount), color);
}

/// The small line under a field of a line.
fn under(ui: *Ui, theme: *const Theme, text: []const u8) !void {
    try texts.label(ui, theme, .{ .name = "under" }, text, .{ .kind = .caption, .width = .{ .grow = 1 } });
}

/// Where the category of a line comes from: "Prefixo IFOOD" or "Histórico"; blank for one the user chose, or none.
fn sourceOf(context: *Context, line: reviews.Line, picked: ?Id) ![]const u8 {
    if (!ids.eql(picked orelse return "", line.category orelse return "")) return "";
    if (line.source == .history) return messages.text("importing.ui.source.history");
    return messages.fill(context.scratch, "importing.ui.source.rule", &.{.{ .name = "prefix", .value = .{ .text = line.prefix() } }});
}

/// The field of the category of a line; pressed, its list opens.
fn category(ui: *Ui, theme: *const Theme, lines: Lines, index: usize) !void {
    const edits = lines.edits;
    const picked = lines.chosen.choices[index].category;
    const shown: dropdowns.Shown = .{
        .chosen = if (picked) |id| placeOf(lines.offered.ids, id) else null,
        .options = lines.offered.options,
        .placeholder = messages.text("importing.ui.choose"),
    };
    // The list is one: a field that is not the one open looks closed.
    var closed: dropdowns.Dropdown = edits.category;
    closed.open = false;
    const own = edits.category.open and edits.open == index;
    const state = if (own) &edits.category else &closed;
    if (!try dropdowns.field(ui, theme, .{ .name = "category" }, state, shown)) return;
    edits.category = state.*;
    edits.open = index;
}

pub fn placeOf(all: []const Id, wanted: Id) ?usize {
    for (all, 0..) |id, index| {
        if (ids.eql(id, wanted)) return index;
    }
    return null;
}

/// The list of the categories, while a line has it open: over the whole screen, from which its place is reckoned.
pub fn popup(ui: *Ui, theme: *const Theme, context: *Context, chosen: Chosen, edits: *Edits) !void {
    if (!edits.category.open or edits.open >= chosen.choices.len) return;
    const offered = try categories(context);
    const offer: dropdowns.Offer = .{ .options = offered.options, .none = messages.text("chart.ui.none") };
    const picked = try dropdowns.popup(ui, theme, .{ .name = "categories" }, &edits.category, offer) orelse return;
    chosen.choices[edits.open].category = offered.ids[picked];
}

pub fn situation(status: reviews.Status) []const u8 {
    return switch (status) {
        .duplicate => messages.text("importing.ui.situation.in_book"),
        .closed => messages.text("importing.ui.situation.closed"),
        .new => messages.text("importing.ui.situation.new"),
    };
}

/// What the foot was pressed for.
const Foot = enum { none, cancel, import };

/// How many lines go and their total, how many are in the book already, why they can't go yet; Cancelar and Importar.
fn foot(ui: *Ui, theme: *const Theme, context: *Context, chosen: Chosen) !Foot {
    const totals = @import("domain/importing.zig").review.totals;
    const found = totals.of(chosen.review.lines, chosen.choices);
    const count = found.count;
    var missing: u32 = 0;
    for (chosen.review.lines, chosen.choices) |line, choice| {
        missing += @intFromBool(line.status == .new and choice.include and choice.category == null);
    }
    const reviewing = @import("application/usecases/review_use_case.zig");
    const warning = try reviewing.warningOf(context.scratch, @intCast(count), missing);

    _ = try ui.open(.{ .name = "foot" }, .{ .axis = .row, .width = .{ .grow = 1 }, .cross = .center, .gap = ui.px(theme.space.medium) });
    const text = try messages.fill(context.scratch, "importing.ui.foot", &.{
        .{ .name = "count", .value = .{ .plain = @intCast(count) } },
        .{ .name = "total", .value = .{ .text = try context.amount(found.sum) } },
        .{ .name = "seen", .value = .{ .plain = @intCast(found.seen) } },
    });
    _ = try ui.open(.{ .name = "names" }, .{ .width = .{ .grow = 1 } });
    try texts.label(ui, theme, .{ .name = "count" }, text, .{ .kind = .muted, .width = .{ .grow = 1 } });
    // The line is always there, so the table keeps its height.
    const dialogs = @import("infrastructure/ui/widgets/dialog.zig");
    try dialogs.said(ui, theme, warning);
    try ui.close();
    const cancel = try buttons.button(ui, theme, .{ .name = "cancel" }, messages.text("ui.common.cancel"), .{});
    const title = try messages.fill(context.scratch, "importing.ui.import_lines", &.{.{ .name = "count", .value = .{ .plain = @intCast(count) } }});
    const how: buttons.Options = .{ .kind = .primary, .off = warning.len > 0 };
    const pressed = try buttons.button(ui, theme, .{ .name = "import" }, title, how);
    try ui.close();
    if (cancel) return .cancel;
    return if (pressed) .import else .none;
}
