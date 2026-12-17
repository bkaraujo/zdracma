// imports: 22
//! The drawer of an entry: it comes in from the right over the statement, and goes back the same way. At its top the
//! title, Editar and Excluir (Salvar and Cancelar while editing); then Data, Valor, Situação, Parcelas and the year whose
//! lines show; the lines (Pernas), each with Vincular, Estornar and Excluir; the reversals and refunds (Estornos), each
//! with Excluir; and the note (Anotação). Editar frees the title, the mark, the note and the lines, there
//! (`entry_edit.zig`); Excluir asks first (`entry_removal.zig`).
const std = @import("std");

const writes = @import("infrastructure/ui/screens/entry_writes.zig");
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const edits = @import("infrastructure/ui/screens/dialog/entry_edit.zig");
const widths = edits.widths;
const removals = @import("infrastructure/ui/screens/dialog/entry_removal.zig");
const lines = @import("domain/ledger/lines.zig");
const reversals = @import("domain/ledger/reversal.zig");
const model = @import("domain/ledger/transaction.zig");
const Transaction = model.Transaction;
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const buttons = @import("infrastructure/ui/widgets/button.zig");
const cards = @import("infrastructure/ui/widgets/card.zig");
const dropdowns = @import("infrastructure/ui/widgets/dropdown.zig");
const icons = @import("infrastructure/ui/widgets/icon.zig");
const texts = @import("infrastructure/ui/widgets/text.zig");

/// How long it takes to come in, and to go, in milliseconds.
pub const coming = 260;
pub const going = 200;

pub const Drawer = struct {
    /// The entry shown; null when closed.
    shown: ?Id = null,
    /// When it began to come in, or to go (`Context.now`); null until the frame that first draws it.
    since: ?i64 = null,
    leaving: bool = false,
    /// The year whose lines show: the period's when it opens; the first the entry has when it has none in it.
    year: u16 = 0,
    years: dropdowns.Dropdown,
    /// How far its body is scrolled, physical pixels.
    scroll: i32 = 0,
    said: contexts.Note = .{},
    edit: edits.Edit,

    pub fn init(gpa: std.mem.Allocator) Drawer {
        return .{ .years = .init(gpa), .edit = .init(gpa) };
    }

    pub fn deinit(self: *Drawer) void {
        self.years.deinit();
        self.edit.deinit();
    }

    /// Opens on `found`, its fields free when `editing`.
    pub fn show(self: *Drawer, context: *const Context, found: *const Transaction, editing: bool) !void {
        self.forget();
        self.shown = found.id;
        self.year = context.period.year;
        if (editing) try self.edit.start(context, found);
    }

    /// Goes back to the right; gone when it gets there.
    pub fn close(self: *Drawer) void {
        if (self.shown == null or self.leaving) return;
        self.leaving = true;
        self.since = null;
    }

    fn forget(self: *Drawer) void {
        self.edit.clear();
        self.years.open = false;
        self.* = .{ .years = self.years, .edit = self.edit };
    }

    /// The time of its next frame while it moves; null when still or closed.
    pub fn wake(self: *const Drawer, now: i64) ?i64 {
        if (self.shown == null) return null;
        const since = self.since orelse return now;
        return if (now - since <= self.length()) now + 16 else null;
    }

    fn length(self: *const Drawer) i64 {
        return if (self.leaving) going else coming;
    }

    /// How much of it is in sight: 0 out of the screen, 1 in place. In fast and slows down; out slow and speeds up.
    pub fn presence(self: *const Drawer, now: i64) f32 {
        const since = self.since orelse return if (self.leaving) 1 else 0;
        const time = std.math.clamp(@as(f32, @floatFromInt(now - since)) / @as(f32, @floatFromInt(self.length())), 0, 1);
        if (self.leaving) return 1 - time * time;
        const rest = 1 - time;
        return 1 - rest * rest * rest;
    }

    /// Over the shell, at the root; Excluir hands the entry to `removal`.
    pub fn build(self: *Drawer, ui: *Ui, theme: *const themes.Theme, context: *Context, removal: *removals.Removal) !void {
        const id = self.shown orelse return;
        const found = context.ledger().transactions.find(id) orelse return self.forget();
        if (self.since == null) self.since = context.now;
        const seen = self.presence(context.now);
        if (self.leaving and seen <= 0) return self.forget();
        const area = ui.bounds();
        const width = area.w - std.math.clamp(area.w - ui.px(960), 0, ui.px(320));
        const offset: i32 = @intFromFloat(@round(@as(f32, @floatFromInt(width)) * (1 - seen)));
        _ = try ui.open(.{ .name = "drawer" }, .{ .layer = true, .axis = .row, .justify = .end, .scroll = .{ -offset, 0 } });
        var scrim = theme.palette.scrim;
        scrim.a = @intFromFloat(@round(@as(f32, @floatFromInt(scrim.a)) * seen));
        try ui.paint(.{ .fill = .{ .color = scrim } });
        const outside = try ui.interact(.{});
        ui.trapFocus();
        const busy = removal.open() or dropdowns.dismiss(ui, &self.years) or self.edit.dismiss(ui);
        if (outside.clicked or (!busy and ui.input.take(.escape, .{}))) self.close();
        _ = try ui.open(.{ .name = "panel" }, .{ .width = .{ .fixed = width }, .height = .{ .grow = 1 } });
        try ui.paint(.{ .fill = .{ .color = theme.palette.background } });
        try ui.paint(.{ .border = .{ .color = theme.palette.border } });
        _ = try ui.interact(.{});
        try self.header(ui, theme, context, .{ .found = found, .removal = removal });
        try self.body(ui, theme, context, found);
        try ui.close();
        try ui.close();
        try self.popups(ui, theme, context, found);
    }

    const Target = struct { found: *const Transaction, removal: *removals.Removal };

    /// Close, the title, and what can be done to the entry.
    fn header(self: *Drawer, ui: *Ui, theme: *const themes.Theme, context: *Context, target: Target) !void {
        const found = target.found;
        const padding: uis.Insets = .symmetric(ui.px(theme.space.huge), ui.px(14));
        const box: uis.Box = .{ .axis = .row, .width = .{ .grow = 1 }, .padding = padding, .gap = ui.px(theme.space.medium), .cross = .center };
        _ = try ui.open(.{ .name = "head" }, box);
        try ui.paint(.{ .fill = .{ .color = theme.palette.surface } });
        if (try icons.button(ui, theme, .{ .name = "close" }, .close)) self.close();
        if (self.edit.editing()) try self.edit.header(ui, theme) else {
            try texts.label(ui, theme, .{ .name = "title" }, found.shown(), .{ .kind = .title, .width = .{ .grow = 1 } });
        }
        _ = try ui.open(.{ .name = "actions" }, .{ .axis = .row, .gap = ui.px(theme.space.medium) });
        if (self.edit.editing()) {
            if (try buttons.button(ui, theme, .{ .name = "save" }, "Salvar", .{ .kind = .primary })) try self.save(context, found.id);
            if (try buttons.button(ui, theme, .{ .name = "cancel" }, "Cancelar", .{})) self.discard(context);
        } else {
            if (try buttons.button(ui, theme, .{ .name = "edit" }, "Editar", .{ .kind = .primary })) try self.startEdit(context, found);
            if (try buttons.button(ui, theme, .{ .name = "delete" }, "Excluir", .{ .kind = .danger })) target.removal.ask(found.id);
        }
        try ui.close();
        try ui.close();
    }

    fn startEdit(self: *Drawer, context: *const Context, found: *const Transaction) !void {
        self.said.len = 0;
        try self.edit.start(context, found);
    }

    fn save(self: *Drawer, context: *Context, id: Id) !void {
        if (try self.edit.save(context, id)) |refused| return self.said.set(refused);
        self.said.len = 0;
        self.edit.clear();
        context.book.say("Lançamento salvo");
    }

    fn discard(self: *Drawer, context: *Context) void {
        self.said.len = 0;
        self.edit.clear();
        context.book.say("Edição descartada");
    }

    /// What scrolls under the header: the figures, the lines, the reversals and the note.
    fn body(self: *Drawer, ui: *Ui, theme: *const themes.Theme, context: *Context, found: *const Transaction) !void {
        const frame = try ui.open(.{ .name = "body" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 } });
        ui.clip();
        const content = frame.child("content");
        const tall = if (ui.rectOf(content)) |rect| rect.h else 0;
        const room = if (ui.rectOf(frame)) |rect| rect.h else 0;
        self.scroll = std.math.clamp(self.scroll + ui.takeScroll(frame)[1], 0, @max(tall - room, 0));
        ui.shape().scroll = .{ 0, self.scroll };
        const padding: uis.Insets = .all(ui.px(theme.space.huge));
        _ = try ui.open(.{ .name = "content" }, .{ .width = .{ .grow = 1 }, .padding = padding, .gap = ui.px(theme.space.large) });
        if (self.said.len > 0) try texts.label(ui, theme, .{ .name = "said" }, self.said.text(), .{ .color = theme.palette.negative });
        const years = try yearsOf(context, found);
        const at = std.mem.indexOfScalar(u16, years, self.year) orelse 0;
        const it: Shown = .{ .found = found, .years = years, .at = at, .year = years[at] };
        try self.facts(ui, theme, context, it);
        try self.legs(ui, theme, context, it);
        try self.undoings(ui, theme, context, found);
        try self.note(ui, theme, found);
        try ui.close();
        try ui.close();
    }

    /// The entry, the years of its lines (it has at least one), and the one shown.
    const Shown = struct { found: *const Transaction, years: []const u16, at: usize, year: u16 };

    /// Data, Valor, Situação, Parcelas and Ano.
    fn facts(self: *Drawer, ui: *Ui, theme: *const themes.Theme, context: *const Context, it: Shown) !void {
        const found = it.found;
        _ = try ui.open(.{ .name = "facts" }, .{ .axis = .row, .width = .{ .grow = 1 }, .gap = ui.px(theme.space.medium), .cross = .stretch });
        try fact(ui, theme, "day", "Data", try contexts.day(context.scratch, found.date));
        try fact(ui, theme, "value", "Valor", try context.amount(found.amount()));
        try cards.begin(ui, theme, .{ .name = "status" }, .{});
        try texts.label(ui, theme, .{ .name = "label" }, "Situação", .{ .kind = .caption });
        var mark = found.realized;
        const flag = if (self.edit.editing()) &self.edit.realized else &mark;
        _ = try buttons.checkbox(ui, theme, .{ .name = "realized" }, flag, "Realizado");
        try cards.end(ui);
        const count = try std.fmt.allocPrint(context.scratch, "{d}", .{found.installments});
        try fact(ui, theme, "plan", "Parcelas", count);
        try cards.begin(ui, theme, .{ .name = "year" }, .{ .width = .{ .grow = 2 } });
        try texts.label(ui, theme, .{ .name = "label" }, "Ano", .{ .kind = .caption });
        const labels = try yearLabels(context, found, it.years);
        const shown: dropdowns.Shown = .{ .chosen = it.at, .options = labels, .placeholder = "—" };
        if (it.years.len > 1) {
            _ = try dropdowns.field(ui, theme, .{ .name = "years" }, &self.years, shown);
        } else {
            try texts.label(ui, theme, .{ .name = "only" }, labels[it.at].text, .{ .kind = .strong, .width = .{ .grow = 1 } });
        }
        try cards.end(ui);
        try ui.close();
    }

    /// The lines of the year, as they are or free while editing.
    fn legs(self: *Drawer, ui: *Ui, theme: *const themes.Theme, context: *Context, it: Shown) !void {
        try cards.begin(ui, theme, .{ .name = "legs" }, .{});
        _ = try ui.open(.{ .name = "top" }, .{ .axis = .row, .width = .{ .grow = 1 }, .cross = .center });
        try texts.label(ui, theme, .{ .name = "title" }, "Pernas", .{ .kind = .strong, .width = .{ .grow = 1 } });
        if (self.edit.editing() and try buttons.button(ui, theme, .{ .name = "add" }, "Adicionar perna", .{ .dense = true })) {
            try self.edit.add(.{ .year = it.year, .month = it.found.date.month, .day = it.found.date.day });
            context.book.say("Perna adicionada");
        }
        try ui.close();
        try columnTitles(ui, theme);
        _ = try ui.open(.{ .name = "rows" }, .{ .width = .{ .grow = 1 } });
        if (self.edit.editing()) try self.editedRows(ui, theme, context, it) else try self.shownRows(ui, theme, context, it);
        try ui.close();
        try cards.end(ui);
    }

    fn shownRows(self: *Drawer, ui: *Ui, theme: *const themes.Theme, context: *Context, it: Shown) !void {
        const found = it.found;
        for (try lines.of(context.scratch, found.*, .purchase), 0..) |line, index| {
            const day = lines.day(found.*, line);
            if (day.year != it.year) continue;
            _ = try ui.open(.{ .index = index }, rowBox(ui, theme));
            try lineCells(ui, theme, context, line, day);
            _ = try ui.open(.{ .name = "tools" }, toolsBox(ui));
            const locked = context.ledger().isClosed(day);
            if (!locked and try icons.button(ui, theme, .{ .name = "link" }, .link)) {
                try self.startEdit(context, found);
                self.edit.reveal(index, .project);
            }
            if (!found.reversed(line.installment orelse 0) and try icons.button(ui, theme, .{ .name = "reverse" }, .reverse)) {
                try self.reverse(context, found, line.installment orelse 0);
            }
            if (!locked and try icons.button(ui, theme, .{ .name = "delete" }, .delete)) {
                try self.startEdit(context, found);
                self.edit.drop(index);
                context.book.say("Perna retirada; salve para confirmar");
            }
            try ui.close();
            try ui.close();
        }
    }

    fn editedRows(self: *Drawer, ui: *Ui, theme: *const themes.Theme, context: *Context, it: Shown) !void {
        var index: usize = 0;
        while (index < self.edit.rows.items.len) : (index += 1) {
            const row = &self.edit.rows.items[index];
            if (row.day.year != it.year) continue;
            _ = try ui.open(.{ .index = index }, rowBox(ui, theme));
            if (row.locked) {
                try lineCells(ui, theme, context, row.line, edits.stored(row.day));
                try texts.label(ui, theme, .{ .name = "closed" }, "Mês fechado", .{ .kind = .caption, .width = .{ .fixed = ui.px(widths.actions) } });
            } else {
                try self.edit.cells(ui, theme, context, index);
                _ = try ui.open(.{ .name = "tools" }, toolsBox(ui));
                const dropped = try icons.button(ui, theme, .{ .name = "delete" }, .delete);
                try ui.close();
                if (dropped) {
                    self.edit.drop(index);
                    context.book.say("Perna retirada; salve para confirmar");
                }
            }
            try ui.close();
        }
    }

    /// Reverses installment `number` (zero: what is paid at once) today, keeping the reversals and refunds there are.
    fn reverse(self: *Drawer, context: *Context, found: *const Transaction, number: u16) !void {
        const kept = try reversals.kept(context.scratch, found.*);
        const days = try std.mem.concat(context.scratch, reversals.Day, &.{ kept.days, &.{.{ .installment = number, .day = context.today }} });
        const spec: reversals.ReverseSpec = .{ .id = found.id, .days = days, .refunds = kept.refunds, .source = .{ .random = context.book.io } };
        try self.answer(context, try writes.reverse(context, spec), "Estorno lançado");
    }

    fn answer(self: *Drawer, context: *Context, refused: anytype, done: []const u8) !void {
        if (refused) |found| return self.said.set(try context.refusal(found));
        self.said.len = 0;
        context.book.say(done);
    }

    /// The reversals and refunds, each with what takes it back.
    fn undoings(self: *Drawer, ui: *Ui, theme: *const themes.Theme, context: *Context, found: *const Transaction) !void {
        try cards.begin(ui, theme, .{ .name = "reversals" }, .{});
        try texts.label(ui, theme, .{ .name = "title" }, "Estornos", .{ .kind = .strong });
        const found_lines = try lines.of(context.scratch, found.*, .undoing);
        if (found_lines.len == 0) try texts.label(ui, theme, .{ .name = "none" }, "Nenhum estorno.", .{ .kind = .muted });
        for (found_lines, 0..) |line, index| {
            _ = try ui.open(.{ .index = index }, rowBox(ui, theme));
            const kind = if (line.kind == .reversal) "Estorno" else "Devolução";
            try texts.label(ui, theme, .{ .name = "kind" }, kind, .{ .width = .{ .fixed = ui.px(widths.day) } });
            try lineCells(ui, theme, context, line, lines.day(found.*, line));
            _ = try ui.open(.{ .name = "tools" }, toolsBox(ui));
            const dropped = try icons.button(ui, theme, .{ .name = "delete" }, .delete);
            try ui.close();
            try ui.close();
            if (dropped) try self.undo(context, found, line);
        }
        try cards.end(ui);
    }

    /// Takes back the reversal or refund of `line`, keeping the others.
    // unwraps: 1
    fn undo(self: *Drawer, context: *Context, found: *const Transaction, line: lines.Line) !void {
        const kept = try reversals.kept(context.scratch, found.*);
        var days: std.ArrayList(reversals.Day) = .empty;
        for (kept.days) |day| {
            if (line.kind != .reversal or day.installment != (line.installment orelse 0)) try days.append(context.scratch, day);
        }
        var refunds: std.ArrayList(reversals.Refund) = .empty;
        var gone = line.kind != .refund;
        for (kept.refunds) |refund| {
            // Only a refund's line is looked at, and it has the memo of its item.
            if (!gone and std.mem.eql(u8, refund.item, line.memo.?) and refund.amount.eql(line.amount)) {
                gone = true;
            } else try refunds.append(context.scratch, refund);
        }
        const source: ids.Source = .{ .random = context.book.io };
        const spec: reversals.ReverseSpec = .{ .id = found.id, .days = days.items, .refunds = refunds.items, .source = source };
        try self.answer(context, try writes.reverse(context, spec), "Estorno excluído");
    }

    fn note(self: *Drawer, ui: *Ui, theme: *const themes.Theme, found: *const Transaction) !void {
        try cards.begin(ui, theme, .{ .name = "note" }, .{});
        try texts.label(ui, theme, .{ .name = "title" }, "Anotação", .{ .kind = .strong });
        if (self.edit.editing()) {
            const fields = @import("infrastructure/ui/widgets/field.zig");
            _ = try fields.field(ui, theme, .{ .name = "text" }, &self.edit.note, .{ .placeholder = "Escreva uma anotação" });
        } else {
            const text = found.note orelse "Sem anotação.";
            try texts.label(ui, theme, .{ .name = "text" }, text, .{ .kind = if (found.note == null) .muted else .body, .width = .{ .grow = 1 } });
        }
        try cards.end(ui);
    }

    /// The year's list and the edit's lists and calendar, over the drawer.
    fn popups(self: *Drawer, ui: *Ui, theme: *const themes.Theme, context: *const Context, found: *const Transaction) !void {
        const years = try yearsOf(context, found);
        const offer: dropdowns.Offer = .{ .options = try yearLabels(context, found, years), .none = "Nenhum ano." };
        if (try dropdowns.popup(ui, theme, .{ .name = "years" }, &self.years, offer)) |at| self.year = years[at];
        if (self.edit.editing()) try self.edit.popups(ui, theme, context);
    }
};

/// The years the lines of the purchase fall in, in order.
fn yearsOf(context: *const Context, found: *const Transaction) ![]const u16 {
    var years: std.ArrayList(u16) = .empty;
    for (try lines.of(context.scratch, found.*, .purchase)) |line| {
        const year = lines.day(found.*, line).year;
        if (std.mem.indexOfScalar(u16, years.items, year) == null) try years.append(context.scratch, year);
    }
    std.mem.sort(u16, years.items, {}, std.sort.asc(u16));
    return years.items;
}

/// "2026 · 3 parcelas · R$ 1.169,70": the year, its installments and what they move.
fn yearLabels(context: *const Context, found: *const Transaction, years: []const u16) ![]const dropdowns.Option {
    const options = try context.scratch.alloc(dropdowns.Option, years.len);
    for (years, options) |year, *option| {
        var count: usize = 0;
        var total: i64 = 0;
        for (try lines.of(context.scratch, found.*, .purchase)) |line| {
            if (lines.day(found.*, line).year != year) continue;
            count += 1;
            total += line.amount.cents;
        }
        const nouns: [2][]const u8 = if (found.installed()) .{ "parcela", "parcelas" } else .{ "perna", "pernas" };
        const noun = nouns[@intFromBool(count != 1)];
        const value = try contexts.cents(context.scratch, total);
        option.* = .{ .text = try std.fmt.allocPrint(context.scratch, "{d} · {d} {s} · {s}", .{ year, count, noun, value }) };
    }
    return options;
}

fn fact(ui: *Ui, theme: *const themes.Theme, comptime name: []const u8, title: []const u8, value: []const u8) !void {
    try cards.begin(ui, theme, .{ .name = name }, .{});
    try texts.label(ui, theme, .{ .name = "label" }, title, .{ .kind = .caption });
    try texts.label(ui, theme, .{ .name = "value" }, value, .{ .kind = .strong, .width = .{ .grow = 1 } });
    try cards.end(ui);
}

fn rowBox(ui: *const Ui, theme: *const themes.Theme) uis.Box {
    const height: uis.Size = .{ .fixed = ui.px(theme.row + 8) };
    return .{ .axis = .row, .width = .{ .grow = 1 }, .height = height, .gap = ui.px(theme.space.medium), .cross = .center };
}

fn toolsBox(ui: *const Ui) uis.Box {
    return .{ .axis = .row, .width = .{ .fixed = ui.px(widths.actions) }, .justify = .end };
}

/// Dia, Parcela, Saída, Entrada, Item, Projeto, Valor and Ações over the lines.
fn columnTitles(ui: *Ui, theme: *const themes.Theme) !void {
    _ = try ui.open(.{ .name = "titles" }, .{ .axis = .row, .width = .{ .grow = 1 }, .gap = ui.px(theme.space.medium) });
    const fixed = struct {
        fn of(u: *const Ui, logical: i32) uis.Size {
            return .{ .fixed = u.px(logical) };
        }
    };
    const titles = [_]struct { []const u8, ?i32, uis.TextAlign }{
        .{ "Dia", widths.day, .left },          .{ "Parcela", widths.installment, .center },
        .{ "Saída", null, .left },              .{ "Entrada", null, .left },
        .{ "Item", widths.memo, .left },        .{ "Projeto", widths.project, .left },
        .{ "Valor", widths.value, .right },     .{ "Ações", widths.actions, .right },
    };
    for (titles, 0..) |title, index| {
        const width: uis.Size = if (title[1]) |logical| fixed.of(ui, logical) else .{ .grow = 1 };
        try texts.label(ui, theme, .{ .index = index }, title[0], .{ .kind = .tag, .width = width, .alignment = title[2] });
    }
    try ui.close();
}

/// A line as it is: its day, installment, accounts, memo, item and value.
fn lineCells(ui: *Ui, theme: *const themes.Theme, context: *const Context, line: lines.Line, day: @import("domain/shared/date.zig").Date) !void {
    try texts.label(ui, theme, .{ .name = "day" }, try contexts.day(context.scratch, day), .{ .width = .{ .fixed = ui.px(widths.day) } });
    const number = if (line.installment) |value| try std.fmt.allocPrint(context.scratch, "{d}", .{value}) else "—";
    const center: texts.Options = .{ .width = .{ .fixed = ui.px(widths.installment) }, .alignment = .center };
    try texts.label(ui, theme, .{ .name = "installment" }, number, center);
    try texts.label(ui, theme, .{ .name = "from" }, context.name(line.from), .{ .width = .{ .grow = 1 } });
    try texts.label(ui, theme, .{ .name = "to" }, context.name(line.to), .{ .width = .{ .grow = 1 } });
    try texts.label(ui, theme, .{ .name = "memo" }, line.memo orelse "—", .{ .kind = .muted, .width = .{ .fixed = ui.px(widths.memo) } });
    const project: texts.Options = .{ .kind = .muted, .width = .{ .fixed = ui.px(widths.project) } };
    try texts.label(ui, theme, .{ .name = "project" }, try itemName(context, line.item), project);
    const value: texts.Options = .{ .kind = .strong, .width = .{ .fixed = ui.px(widths.value) }, .alignment = .right };
    try texts.label(ui, theme, .{ .name = "value" }, try context.amount(line.amount), value);
}

// coverage: off
/// "Projeto · Item", or a dash.
fn itemName(context: *const Context, item: ?Id) ![]const u8 {
    const projects = &context.ledger().projects;
    const found = projects.items.get(item orelse return "—") orelse return "—";
    const project = projects.projects.get(found.project) orelse return found.description;
    return std.fmt.allocPrint(context.scratch, "{s} · {s}", .{ project.name, found.description });
}
