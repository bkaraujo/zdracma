// imports: 23
//! The drawer of an entry: it comes in from the right over the statement, and goes back the same way. At its top the
//! title, Editar and Excluir (Salvar and Cancelar while editing); then Data, Valor, Situação, Parcelas and the year whose
//! lines show; the lines (Pernas), each with Vincular, Estornar and Excluir; the reversals and refunds (Estornos), each
//! with Excluir; and the note (Anotação). Editar frees the title, the mark, the note and the lines, there
//! (`entry_edit.zig`); Excluir asks first (`entry_removal.zig`). What it shows is the report of the entry
//! (`form/reported.zig`): in the client mode the server computes it.
const std = @import("std");

const drawers = @import("application/usecases/drawer_use_case.zig");
const lines = @import("domain/ledger.zig").transaction.lines;
const model = @import("domain/ledger.zig").transaction;
const Transaction = model.Transaction;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const messages = @import("domain/shared.zig").messages;
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const edits = @import("infrastructure/ui/screens/dialog/entry_edit.zig");
const widths = edits.widths;
const removals = @import("infrastructure/ui/screens/dialog/entry_removal.zig");
const writes = @import("infrastructure/ui/screens/entry_writes.zig");
const reported = @import("infrastructure/ui/screens/form/reported.zig");
const waits = @import("infrastructure/ui/screens/wait.zig");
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

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.ui.screens.dialog";

/// The drawer between frames: the entry shown, how far it came in, its edit and the report it shows.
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
    wait: waits.Wait = .{},
    /// The notice of the change on its way, and whether it is the edit's.
    asked: struct { notice: []const u8 = "", edit: bool = false } = .{},
    edit: edits.Edit,
    report: reported.Reported,

    pub fn init(gpa: std.mem.Allocator) Drawer {
        return .{ .years = .init(gpa), .edit = .init(gpa), .report = .init(gpa) };
    }

    pub fn deinit(self: *Drawer) void {
        self.years.deinit();
        self.edit.deinit();
        self.report.deinit();
    }

    /// Opens on `found`, its fields free when `editing`.
    pub fn show(self: *Drawer, context: *const Context, found: *const Transaction, editing: bool) !void {
        self.open(context, found.id);
        if (editing) try self.edit.start(context, found);
    }

    /// Opens on the entry `id`, only shown; it closes by itself when the ledger has none such.
    pub fn open(self: *Drawer, context: *const Context, id: Id) void {
        self.forget();
        self.shown = id;
        self.year = context.period.year;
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
        self.* = .{ .years = self.years, .edit = self.edit, .report = self.report };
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
        if (self.wait.take(context)) |ended| {
            if (ended.refusal) |found| self.said.set(try context.refusal(found)) else self.done(context);
        }
        const id = self.shown orelse return;
        const found = context.ledger().transactions.find(id) orelse return self.forget();
        const report = try self.report.get(context, .{ .entry = id });
        const view: ?*const drawers.Sheet = switch (report) {
            .ready => |ready| if (ready.entry) |*sheet| sheet else return self.forget(),
            else => null,
        };
        if (self.since == null) self.since = context.now;
        const seen = self.presence(context.now);
        if (self.leaving and seen <= 0) return self.forget();

        const time = @import("commons/time.zig");
        var watch: time.clock.Stopwatch = .start();
        const area = ui.bounds();
        const width = area.w - std.math.clamp(area.w - ui.px(960), 0, ui.px(320));
        const offset: i32 = @intFromFloat(@round(@as(f32, @floatFromInt(width)) * (1 - seen)));
        _ = try ui.open(.{ .name = "drawer" }, .{ .layer = true, .axis = .row, .justify = .end, .scroll = .{ -offset, 0 } });
        try shade(ui, theme, seen, area.w - width + offset);
        const outside = try ui.interact(.{});
        ui.trapFocus(null);
        const busy = removal.open() or dropdowns.dismiss(ui, &self.years) or self.edit.dismiss(ui);
        if (outside.clicked or (!busy and ui.input.take(.escape, .{}))) self.close();
        _ = try ui.open(.{ .name = "panel" }, .{ .width = .{ .fixed = width }, .height = .{ .grow = 1 } });
        try ui.paint(.{ .fill = .{ .color = theme.palette.background } });
        try ui.paint(.{ .border = .{ .color = theme.palette.border } });
        _ = try ui.interact(.{});
        const sheet = view orelse return self.waiting(ui, theme, report);
        try self.header(ui, theme, context, .{ .found = found, .view = sheet, .removal = removal });
        const headed = watch.lap();
        const it = try self.shownOf(context, found, sheet);
        try self.body(ui, theme, context, it);
        const bodied = watch.lap();
        try ui.close();
        try ui.close();
        try self.popups(ui, theme, context, it);
        const since = self.since orelse context.now;
        const shown = .{ context.now - since, offset, found.legs.len, headed, bodied };
        watch.verbose(module_name, "drawer at {d} ms, {d} px out, {d} legs: header in {d} us, body in {d} us, popups", shown);
    }

    /// The panel while the entry is on its way from the server: only closing it.
    fn waiting(self: *Drawer, ui: *Ui, theme: *const themes.Theme, report: reported.Found) !void {
        if (try icons.button(ui, theme, .{ .name = "close" }, .close)) self.close();
        try reported.placeholder(ui, theme, report);
        try ui.close();
        try ui.close();
    }

    /// What the top of the drawer works with: the entry, its report and the dialog that Excluir opens.
    const Target = struct { found: *const Transaction, view: *const drawers.Sheet, removal: *removals.Removal };

    /// Close, the title, and what can be done to the entry.
    fn header(self: *Drawer, ui: *Ui, theme: *const themes.Theme, context: *Context, target: Target) !void {
        const found = target.found;
        const padding: uis.Insets = .symmetric(ui.px(theme.space.huge), ui.px(14));
        const box: uis.Box = .{ .axis = .row, .width = .{ .grow = 1 }, .padding = padding, .gap = ui.px(theme.space.medium), .cross = .center };
        _ = try ui.open(.{ .name = "head" }, box);
        try ui.paint(.{ .fill = .{ .color = theme.palette.surface } });
        if (try icons.button(ui, theme, .{ .name = "close" }, .close)) self.close();
        if (self.edit.editing()) try self.edit.header(ui, theme) else {
            try texts.label(ui, theme, .{ .name = "title" }, target.view.title, .{ .kind = .title, .width = .{ .grow = 1 } });
        }
        _ = try ui.open(.{ .name = "actions" }, .{ .axis = .row, .gap = ui.px(theme.space.medium) });
        if (self.edit.editing()) {
            const keep = messages.text("ui.common.save");
            if (try buttons.button(ui, theme, .{ .name = "save" }, keep, .{ .kind = .primary })) try self.save(context, found.id);
            if (try buttons.button(ui, theme, .{ .name = "cancel" }, messages.text("ui.common.cancel"), .{})) self.discard(context);
        } else {
            const change, const remove = .{ messages.text("entry.ui.edit"), messages.text("ui.common.delete") };
            if (try buttons.button(ui, theme, .{ .name = "edit" }, change, .{ .kind = .primary })) try self.startEdit(context, found);
            if (try buttons.button(ui, theme, .{ .name = "delete" }, remove, .{ .kind = .danger })) target.removal.ask(found.id);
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
        self.asked = .{ .notice = messages.text("entry.ui.saved"), .edit = true };
        if (self.wait.hold(context, null)) return;
        self.done(context);
    }

    /// The change asked was kept.
    fn done(self: *Drawer, context: *Context) void {
        self.said.len = 0;
        if (self.asked.edit) self.edit.clear();
        context.book.say(self.asked.notice);
    }

    fn discard(self: *Drawer, context: *Context) void {
        self.said.len = 0;
        self.edit.clear();
        context.book.say(messages.text("entry.ui.discarded"));
    }

    /// What scrolls under the header: the figures, the lines, the reversals and the note.
    fn body(self: *Drawer, ui: *Ui, theme: *const themes.Theme, context: *Context, it: Shown) !void {
        const frame = try ui.open(.{ .name = "body" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 } });
        ui.clip();
        const content = frame.child("content");
        const tall = if (ui.rectOf(content)) |rect| rect.h else 0;
        const room = if (ui.rectOf(frame)) |rect| rect.h else 0;
        self.scroll = std.math.clamp(self.scroll + ui.takeScroll(frame)[1], 0, @max(tall - room, 0));
        ui.shape().scroll = .{ 0, self.scroll };
        const padding: uis.Insets = .all(ui.px(theme.space.huge));
        _ = try ui.open(.{ .name = "content" }, .{ .width = .{ .grow = 1 }, .padding = padding, .gap = ui.px(theme.space.large) });
        const dialogs = @import("infrastructure/ui/widgets/dialog.zig");
        try dialogs.said(ui, theme, self.said.shown(ui.input.edits));
        try self.facts(ui, theme, context, it);
        try self.legs(ui, theme, context, it);
        try self.undoings(ui, theme, context, it);
        try self.note(ui, theme, it.view);
        try ui.close();
        try ui.close();
    }

    /// The entry and its report, the years its lines fall in (it has at least one) with their labels, and the one
    /// shown.
    const Shown = struct {
        found: *const Transaction,
        view: *const drawers.Sheet,
        labels: []const dropdowns.Option,
        at: usize,
        year: u16,
    };

    fn shownOf(self: *const Drawer, context: *const Context, found: *const Transaction, view: *const drawers.Sheet) !Shown {
        var at: usize = 0;
        for (view.years, 0..) |each, index| {
            if (each.year == self.year) at = index;
        }
        const labels = try yearLabels(context, view);
        return .{ .found = found, .view = view, .labels = labels, .at = at, .year = view.years[at].year };
    }

    /// Data, Valor, Situação, Parcelas and Ano; Situação is wide enough for the choice between its two states.
    fn facts(self: *Drawer, ui: *Ui, theme: *const themes.Theme, context: *const Context, it: Shown) !void {
        const view = it.view;
        _ = try ui.open(.{ .name = "facts" }, .{ .axis = .row, .width = .{ .grow = 1 }, .gap = ui.px(theme.space.medium), .cross = .stretch });
        try fact(ui, theme, "day", messages.text("entry.ui.date"), try contexts.day(context.scratch, view.day));
        try fact(ui, theme, "value", messages.text("entry.ui.value"), try context.amount(view.value));
        try cards.begin(ui, theme, .{ .name = "status" }, .{ .width = .{ .grow = 7 } });
        try texts.label(ui, theme, .{ .name = "label" }, messages.text("entry.ui.status"), .{ .kind = .caption });
        const editing = self.edit.editing();
        var kept = view.realized;

        const states = @import("infrastructure/ui/screens/status.zig");
        try states.field(ui, theme, .{ .name = "realized" }, if (editing) &self.edit.realized else &kept, editing);
        try cards.end(ui);
        const count = try std.fmt.allocPrint(context.scratch, "{d}", .{view.installments});
        try fact(ui, theme, "plan", messages.text("entry.ui.installments"), count);
        try cards.begin(ui, theme, .{ .name = "year" }, .{ .width = .{ .grow = 9 } });
        try texts.label(ui, theme, .{ .name = "label" }, messages.text("entry.ui.year"), .{ .kind = .caption });
        const shown: dropdowns.Shown = .{ .chosen = it.at, .options = it.labels, .placeholder = "—" };
        if (view.years.len > 1) {
            _ = try dropdowns.field(ui, theme, .{ .name = "years" }, &self.years, shown);
        } else {
            try texts.label(ui, theme, .{ .name = "only" }, it.labels[it.at].text, .{ .kind = .strong, .width = .{ .grow = 1 } });
        }
        try cards.end(ui);
        try ui.close();
    }

    /// The lines of the year, as they are or free while editing.
    fn legs(self: *Drawer, ui: *Ui, theme: *const themes.Theme, context: *Context, it: Shown) !void {
        try cards.begin(ui, theme, .{ .name = "legs" }, .{});
        _ = try ui.open(.{ .name = "top" }, .{ .axis = .row, .width = .{ .grow = 1 }, .cross = .center });
        try texts.label(ui, theme, .{ .name = "title" }, messages.text("entry.ui.legs"), .{ .kind = .strong, .width = .{ .grow = 1 } });
        if (self.edit.editing() and try buttons.button(ui, theme, .{ .name = "add" }, messages.text("entry.ui.legs.add"), .{ .dense = true })) {
            const date = @import("commons/time.zig").date;
            const month: date.YearMonth = .{ .year = it.year, .month = it.view.day.month };
            // The 29th of February is not of every year.
            try self.edit.add(.{ .year = month.year, .month = month.month, .day = @min(it.view.day.day, date.daysIn(month)) });
            context.book.say(messages.text("entry.ui.legs.added"));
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
        for (it.view.lines, 0..) |line, index| {
            if (line.day.year != it.year) continue;
            _ = try ui.open(.{ .index = index }, rowBox(ui, theme));
            try lineCells(ui, theme, context, line);
            _ = try ui.open(.{ .name = "tools" }, toolsBox(ui));
            if (!line.locked and try icons.button(ui, theme, .{ .name = "link" }, .link)) {
                try self.startEdit(context, found);
                self.edit.reveal(index, .project);
            }
            if (line.reversible and try icons.button(ui, theme, .{ .name = "reverse" }, .reverse)) {
                try self.reverse(context, found, line.installment);
            }
            if (!line.locked and try icons.button(ui, theme, .{ .name = "delete" }, .delete)) {
                try self.startEdit(context, found);
                self.edit.drop(index);
                context.book.say(messages.text("entry.ui.legs.dropped"));
            }
            try ui.close();
            try ui.close();
        }
    }

    fn editedRows(self: *Drawer, ui: *Ui, theme: *const themes.Theme, context: *Context, it: Shown) !void {
        var index: usize = 0;
        while (index < self.edit.rows.items.len) : (index += 1) {
            const row = &self.edit.rows.items[index];
            if (row.year != it.year) continue;
            _ = try ui.open(.{ .index = index }, rowBox(ui, theme));
            if (row.locked) {
                try lineCells(ui, theme, context, try seenOf(context, row.kept(), row.day));
                const closed: texts.Options = .{ .kind = .caption, .width = .{ .fixed = ui.px(widths.actions) } };
                try texts.label(ui, theme, .{ .name = "closed" }, messages.text("entry.ui.legs.closed"), closed);
            } else {
                try self.edit.cells(ui, theme, context, index);
                _ = try ui.open(.{ .name = "tools" }, toolsBox(ui));
                const dropped = try icons.button(ui, theme, .{ .name = "delete" }, .delete);
                try ui.close();
                if (dropped) {
                    self.edit.drop(index);
                    context.book.say(messages.text("entry.ui.legs.dropped"));
                }
            }
            try ui.close();
        }
    }

    /// Reverses installment `number` (zero: what is paid at once) today, keeping the reversals and refunds there are.
    fn reverse(self: *Drawer, context: *Context, found: *const Transaction, number: u16) !void {
        const reversals = @import("domain/ledger.zig").transaction.reversal;
        const day: reversals.Day = .{ .installment = number, .day = context.today };
        const spec = try drawers.reversing(context.scratch, found, day, .{ .random = context.book.io });
        try self.answer(context, try writes.reverse(context, spec), messages.text("entry.ui.reversal.saved"));
    }

    fn answer(self: *Drawer, context: *Context, refused: anytype, notice: []const u8) !void {
        if (refused) |found| return self.said.set(try context.refusal(found));
        self.asked = .{ .notice = notice };
        if (self.wait.hold(context, null)) return;
        self.done(context);
    }

    /// The reversals and refunds, each with what takes it back.
    fn undoings(self: *Drawer, ui: *Ui, theme: *const themes.Theme, context: *Context, it: Shown) !void {
        try cards.begin(ui, theme, .{ .name = "reversals" }, .{});
        try texts.label(ui, theme, .{ .name = "title" }, messages.text("entry.ui.reversals"), .{ .kind = .strong });
        const shown = it.view.undoings;
        if (shown.len == 0) try texts.label(ui, theme, .{ .name = "none" }, messages.text("entry.ui.reversals.none"), .{ .kind = .muted });
        for (shown, 0..) |line, index| {
            _ = try ui.open(.{ .index = index }, rowBox(ui, theme));
            const kind = if (line.refund) messages.text("entry.ui.refund") else messages.text("entry.ui.reversal");
            try texts.label(ui, theme, .{ .name = "kind" }, kind, .{ .width = .{ .fixed = ui.px(widths.day) } });
            try lineCells(ui, theme, context, line);
            _ = try ui.open(.{ .name = "tools" }, toolsBox(ui));
            const dropped = try icons.button(ui, theme, .{ .name = "delete" }, .delete);
            try ui.close();
            try ui.close();
            if (dropped) try self.undo(context, it.found, index);
        }
        try cards.end(ui);
    }

    /// Takes back the reversal or refund at place `index`, keeping the others.
    fn undo(self: *Drawer, context: *Context, found: *const Transaction, index: usize) !void {
        const undone = try lines.of(context.scratch, found.*, .undoing);
        // The report may be older than the ledger.
        if (index >= undone.len) return;
        const spec = try drawers.undoing(context.scratch, found, undone[index], .{ .random = context.book.io });
        try self.answer(context, try writes.reverse(context, spec), messages.text("entry.ui.reversal.removed"));
    }

    fn note(self: *Drawer, ui: *Ui, theme: *const themes.Theme, view: *const drawers.Sheet) !void {
        try cards.begin(ui, theme, .{ .name = "note" }, .{});
        try texts.label(ui, theme, .{ .name = "title" }, messages.text("entry.ui.annotation"), .{ .kind = .strong });
        if (self.edit.editing()) {
            const fields = @import("infrastructure/ui/widgets/field.zig");
            _ = try fields.field(ui, theme, .{ .name = "text" }, &self.edit.note, .{ .placeholder = messages.text("entry.ui.annotation.hint") });
        } else {
            const text = view.note orelse messages.text("entry.ui.annotation.none");
            try texts.label(ui, theme, .{ .name = "text" }, text, .{ .kind = if (view.note == null) .muted else .body, .width = .{ .grow = 1 } });
        }
        try cards.end(ui);
    }

    /// The year's list and the edit's lists and calendar, over the drawer.
    fn popups(self: *Drawer, ui: *Ui, theme: *const themes.Theme, context: *const Context, it: Shown) !void {
        const offer: dropdowns.Offer = .{ .options = it.labels, .none = messages.text("entry.ui.year.none") };
        if (try dropdowns.popup(ui, theme, .{ .name = "years" }, &self.years, offer)) |at| self.year = it.view.years[at].year;
        if (self.edit.editing()) try self.edit.popups(ui, theme, context);
    }
};

/// The screen darkened by how much of the drawer is in sight, only the `width` pixels at its left: the panel, opaque,
/// covers the rest, and blending is what costs most in a frame.
fn shade(ui: *Ui, theme: *const themes.Theme, seen: f32, width: i32) !void {
    var scrim = theme.palette.scrim;
    scrim.a = @intFromFloat(@round(@as(f32, @floatFromInt(scrim.a)) * seen));
    const right = @as(f32, @floatFromInt(width)) / @as(f32, @floatFromInt(@max(ui.bounds().w, 1)));
    try ui.paint(.{ .patch = .{ .span = .{ .left = 0, .top = 0, .right = right, .bottom = 1 }, .color = scrim } });
}

/// "2026 · 3 parcelas · R$ 1.169,70": the year, its installments and what they move.
fn yearLabels(context: *const Context, view: *const drawers.Sheet) ![]const dropdowns.Option {
    const options = try context.scratch.alloc(dropdowns.Option, view.years.len);
    for (view.years, options) |year, *option| {
        const nouns: [2][]const u8 = if (view.installments > 1)
            .{ messages.text("entry.ui.year.installment"), messages.text("entry.ui.year.installments") }
        else
            .{ messages.text("entry.ui.year.leg"), messages.text("entry.ui.year.legs") };
        const noun = nouns[@intFromBool(year.count != 1)];
        const value = try contexts.cents(context.scratch, year.cents);
        option.* = .{ .text = try std.fmt.allocPrint(context.scratch, "{d} · {d} {s} · {s}", .{ year.year, year.count, noun, value }) };
    }
    return options;
}

fn fact(ui: *Ui, theme: *const themes.Theme, comptime name: []const u8, title: []const u8, value: []const u8) !void {
    try cards.begin(ui, theme, .{ .name = name }, .{ .width = .{ .grow = 4 } });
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
    // A width of `widths` (logical pixels) as a size of the layout.
    const fixed = struct {
        fn of(u: *const Ui, logical: i32) uis.Size {
            return .{ .fixed = u.px(logical) };
        }
    };
    // Title, width in logical pixels (null shares what is left) and alignment of each column.
    const titles = [_]struct { []const u8, ?i32, uis.TextAlign }{
        .{ messages.text("entry.ui.leg.day"), widths.day, .left },
        .{ messages.text("entry.ui.leg.installment"), widths.installment, .center },
        .{ messages.text("entry.ui.kind.outgoing"), null, .left },
        .{ messages.text("entry.ui.kind.incoming"), null, .left },
        .{ messages.text("entry.ui.leg.item"), widths.memo, .left },
        .{ messages.text("entry.ui.leg.project"), widths.project, .left },
        .{ messages.text("entry.ui.value"), widths.value, .right },
        .{ messages.text("entry.ui.leg.actions"), widths.actions, .right },
    };
    for (titles, 0..) |title, index| {
        const width: uis.Size = if (title[1]) |logical| fixed.of(ui, logical) else .{ .grow = 1 };
        try texts.label(ui, theme, .{ .index = index }, title[0], .{ .kind = .tag, .width = width, .alignment = title[2] });
    }
    try ui.close();
}

/// A line of the ledger as it shows: for the one of a closed month, while the entry is edited.
fn seenOf(context: *const Context, line: lines.Line, day: @import("commons/time.zig").date.Date) !drawers.Seen {
    return drawers.seenRow(.{
        .line = line,
        .day = day,
        .from = context.name(line.from),
        .to = context.name(line.to),
        .item = try drawers.itemName(context.scratch, context.ledger(), line.item),
        .locked = true,
        .reversible = false,
    });
}

/// A line as it is: its day, installment, accounts, memo, item and value.
fn lineCells(ui: *Ui, theme: *const themes.Theme, context: *const Context, line: drawers.Seen) !void {
    try texts.label(ui, theme, .{ .name = "day" }, try contexts.day(context.scratch, line.day), .{ .width = .{ .fixed = ui.px(widths.day) } });
    const number = if (line.installment != 0) try std.fmt.allocPrint(context.scratch, "{d}", .{line.installment}) else "—";
    const center: texts.Options = .{ .width = .{ .fixed = ui.px(widths.installment) }, .alignment = .center };
    try texts.label(ui, theme, .{ .name = "installment" }, number, center);
    try texts.label(ui, theme, .{ .name = "from" }, line.from, .{ .width = .{ .grow = 1 } });
    try texts.label(ui, theme, .{ .name = "to" }, line.to, .{ .width = .{ .grow = 1 } });
    try texts.label(ui, theme, .{ .name = "memo" }, line.memo orelse "—", .{ .kind = .muted, .width = .{ .fixed = ui.px(widths.memo) } });
    const project: texts.Options = .{ .kind = .muted, .width = .{ .fixed = ui.px(widths.project) } };
    try texts.label(ui, theme, .{ .name = "project" }, line.item, project);
    const value: texts.Options = .{ .kind = .strong, .width = .{ .fixed = ui.px(widths.value) }, .alignment = .right };
    try texts.label(ui, theme, .{ .name = "value" }, try context.amount(line.value), value);
}
