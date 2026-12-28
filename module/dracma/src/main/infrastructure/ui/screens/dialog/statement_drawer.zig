// imports: 22
//! The drawer of an entry: it comes in from the right over the statement, and goes back the same way. At its top the
//! title, Editar and Excluir (Salvar and Cancelar while editing); then Data, Valor, Situação, Parcelas and the year whose
//! lines show; the lines (Pernas), each with Vincular, Estornar and Excluir; the reversals and refunds (Estornos), each
//! with Excluir; and the note (Anotação). Editar frees the title, the mark, the note and the lines, there
//! (`entry_edit.zig`); Excluir asks first (`entry_removal.zig`).
const std = @import("std");

const lines = @import("domain/ledger/lines.zig");
const reversals = @import("domain/ledger/reversal.zig");
const model = @import("domain/ledger/transaction.zig");
const Transaction = model.Transaction;
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const messages = @import("domain/shared/messages.zig");
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const edits = @import("infrastructure/ui/screens/dialog/entry_edit.zig");
const widths = edits.widths;
const removals = @import("infrastructure/ui/screens/dialog/entry_removal.zig");
const writes = @import("infrastructure/ui/screens/entry_writes.zig");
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

const module_name: []const u8 = "dracma.infrastructure.ui.screens.dialog";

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
        if (self.wait.take(context)) |ended| {
            if (ended.refusal) |found| self.said.set(try context.refusal(found)) else self.done(context);
        }
        const id = self.shown orelse return;
        const found = context.ledger().transactions.find(id) orelse return self.forget();
        if (self.since == null) self.since = context.now;
        const seen = self.presence(context.now);
        if (self.leaving and seen <= 0) return self.forget();

        const clock = @import("commons/clock.zig");
        var watch: clock.Stopwatch = .start();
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
        try self.header(ui, theme, context, .{ .found = found, .removal = removal });
        const headed = watch.lap();
        const it = try self.shownOf(context, found);
        try self.body(ui, theme, context, it);
        const bodied = watch.lap();
        try ui.close();
        try ui.close();
        try self.popups(ui, theme, context, it);
        const since = self.since orelse context.now;
        const shown = .{ context.now - since, offset, found.legs.len, headed, bodied };
        watch.verbose(module_name, "drawer at {d} ms, {d} px out, {d} legs: header in {d} us, body in {d} us, popups", shown);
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
        try dialogs.said(ui, theme, self.said.text());
        try self.facts(ui, theme, context, it);
        try self.legs(ui, theme, context, it);
        try self.undoings(ui, theme, context, it.found);
        try self.note(ui, theme, it.found);
        try ui.close();
        try ui.close();
    }

    /// The entry, its lines, the years they fall in (it has at least one) with their labels, and the one shown. Found
    /// once a frame: an entry may have hundreds of legs.
    const Shown = struct {
        found: *const Transaction,
        lines: []const lines.Line,
        years: []const Year,
        labels: []const dropdowns.Option,
        at: usize,
        year: u16,
    };

    fn shownOf(self: *const Drawer, context: *const Context, found: *const Transaction) !Shown {
        const purchase = try lines.of(context.scratch, found.*, .purchase);
        const years = try yearsOf(context, found, purchase);
        var at: usize = 0;
        for (years, 0..) |each, index| {
            if (each.year == self.year) at = index;
        }
        const labels = try yearLabels(context, found, years);
        return .{ .found = found, .lines = purchase, .years = years, .labels = labels, .at = at, .year = years[at].year };
    }

    /// Data, Valor, Situação, Parcelas and Ano.
    fn facts(self: *Drawer, ui: *Ui, theme: *const themes.Theme, context: *const Context, it: Shown) !void {
        const found = it.found;
        _ = try ui.open(.{ .name = "facts" }, .{ .axis = .row, .width = .{ .grow = 1 }, .gap = ui.px(theme.space.medium), .cross = .stretch });
        try fact(ui, theme, "day", messages.text("entry.ui.date"), try contexts.day(context.scratch, found.date));
        try fact(ui, theme, "value", messages.text("entry.ui.value"), try context.amount(found.amount()));
        try cards.begin(ui, theme, .{ .name = "status" }, .{});
        try texts.label(ui, theme, .{ .name = "label" }, messages.text("entry.ui.status"), .{ .kind = .caption });
        var mark = found.realized;
        const flag = if (self.edit.editing()) &self.edit.realized else &mark;
        _ = try buttons.checkbox(ui, theme, .{ .name = "realized" }, flag, messages.text("entry.ui.realized"));
        try cards.end(ui);
        const count = try std.fmt.allocPrint(context.scratch, "{d}", .{found.installments});
        try fact(ui, theme, "plan", messages.text("entry.ui.installments"), count);
        try cards.begin(ui, theme, .{ .name = "year" }, .{ .width = .{ .grow = 2 } });
        try texts.label(ui, theme, .{ .name = "label" }, messages.text("entry.ui.year"), .{ .kind = .caption });
        const shown: dropdowns.Shown = .{ .chosen = it.at, .options = it.labels, .placeholder = "—" };
        if (it.years.len > 1) {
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
            const date = @import("domain/shared/date.zig");
            const month: date.YearMonth = .{ .year = it.year, .month = it.found.date.month };
            // The 29th of February is not of every year.
            try self.edit.add(.{ .year = month.year, .month = month.month, .day = @min(it.found.date.day, date.daysIn(month)) });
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
        for (it.lines, 0..) |line, index| {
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
                try lineCells(ui, theme, context, row.kept(), edits.stored(row.day));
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
        const kept = try reversals.kept(context.scratch, found.*);
        const days = try std.mem.concat(context.scratch, reversals.Day, &.{ kept.days, &.{.{ .installment = number, .day = context.today }} });
        const spec: reversals.ReverseSpec = .{ .id = found.id, .days = days, .refunds = kept.refunds, .source = .{ .random = context.book.io } };
        try self.answer(context, try writes.reverse(context, spec), messages.text("entry.ui.reversal.saved"));
    }

    fn answer(self: *Drawer, context: *Context, refused: anytype, notice: []const u8) !void {
        if (refused) |found| return self.said.set(try context.refusal(found));
        self.asked = .{ .notice = notice };
        if (self.wait.hold(context, null)) return;
        self.done(context);
    }

    /// The reversals and refunds, each with what takes it back.
    fn undoings(self: *Drawer, ui: *Ui, theme: *const themes.Theme, context: *Context, found: *const Transaction) !void {
        try cards.begin(ui, theme, .{ .name = "reversals" }, .{});
        try texts.label(ui, theme, .{ .name = "title" }, messages.text("entry.ui.reversals"), .{ .kind = .strong });
        const found_lines = try lines.of(context.scratch, found.*, .undoing);
        if (found_lines.len == 0) try texts.label(ui, theme, .{ .name = "none" }, messages.text("entry.ui.reversals.none"), .{ .kind = .muted });
        for (found_lines, 0..) |line, index| {
            _ = try ui.open(.{ .index = index }, rowBox(ui, theme));
            const kind = if (line.kind == .reversal) messages.text("entry.ui.reversal") else messages.text("entry.ui.refund");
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
    fn undo(self: *Drawer, context: *Context, found: *const Transaction, line: lines.Line) !void {
        const kept = try reversals.kept(context.scratch, found.*);
        var days: std.ArrayList(reversals.Day) = .empty;
        for (kept.days) |day| {
            if (line.kind != .reversal or day.installment != (line.installment orelse 0)) try days.append(context.scratch, day);
        }
        var refunds: std.ArrayList(reversals.Refund) = .empty;
        var gone = line.kind != .refund;
        for (kept.refunds) |refund| {
            if (!gone and sameRefund(found.*, line, refund)) {
                gone = true;
            } else try refunds.append(context.scratch, refund);
        }
        const source: ids.Source = .{ .random = context.book.io };
        const spec: reversals.ReverseSpec = .{ .id = found.id, .days = days.items, .refunds = refunds.items, .source = source };
        try self.answer(context, try writes.reverse(context, spec), messages.text("entry.ui.reversal.removed"));
    }

    fn note(self: *Drawer, ui: *Ui, theme: *const themes.Theme, found: *const Transaction) !void {
        try cards.begin(ui, theme, .{ .name = "note" }, .{});
        try texts.label(ui, theme, .{ .name = "title" }, messages.text("entry.ui.annotation"), .{ .kind = .strong });
        if (self.edit.editing()) {
            const fields = @import("infrastructure/ui/widgets/field.zig");
            _ = try fields.field(ui, theme, .{ .name = "text" }, &self.edit.note, .{ .placeholder = messages.text("entry.ui.annotation.hint") });
        } else {
            const text = found.note orelse messages.text("entry.ui.annotation.none");
            try texts.label(ui, theme, .{ .name = "text" }, text, .{ .kind = if (found.note == null) .muted else .body, .width = .{ .grow = 1 } });
        }
        try cards.end(ui);
    }

    /// The year's list and the edit's lists and calendar, over the drawer.
    fn popups(self: *Drawer, ui: *Ui, theme: *const themes.Theme, context: *const Context, it: Shown) !void {
        const offer: dropdowns.Offer = .{ .options = it.labels, .none = messages.text("entry.ui.year.none") };
        if (try dropdowns.popup(ui, theme, .{ .name = "years" }, &self.years, offer)) |at| self.year = it.years[at].year;
        if (self.edit.editing()) try self.edit.popups(ui, theme, context);
    }
};

/// Whether `refund` is that of `line`: the same item (none in one written without its memo), value and day.
fn sameRefund(found: Transaction, line: lines.Line, refund: reversals.Refund) bool {
    const same = std.mem.eql(u8, refund.item, line.memo orelse "") and refund.amount.eql(line.amount);
    return same and std.meta.eql(refund.day, lines.day(found, line));
}

/// The screen darkened by how much of the drawer is in sight, only the `width` pixels at its left: the panel, opaque,
/// covers the rest, and blending is what costs most in a frame.
fn shade(ui: *Ui, theme: *const themes.Theme, seen: f32, width: i32) !void {
    var scrim = theme.palette.scrim;
    scrim.a = @intFromFloat(@round(@as(f32, @floatFromInt(scrim.a)) * seen));
    const right = @as(f32, @floatFromInt(width)) / @as(f32, @floatFromInt(@max(ui.bounds().w, 1)));
    try ui.paint(.{ .patch = .{ .span = .{ .left = 0, .top = 0, .right = right, .bottom = 1 }, .color = scrim } });
}

/// A year the lines of the purchase fall in: how many, and what they move.
const Year = struct { year: u16, count: usize = 0, cents: i64 = 0 };

/// The years of `purchase`, the lines of the entry, in order.
fn yearsOf(context: *const Context, found: *const Transaction, purchase: []const lines.Line) ![]const Year {
    var years: std.array_hash_map.Auto(u16, Year) = .empty;
    for (purchase) |line| {
        const year = lines.day(found.*, line).year;
        const entry = try years.getOrPutValue(context.scratch, year, .{ .year = year });
        entry.value_ptr.count += 1;
        entry.value_ptr.cents += line.amount.cents;
    }
    const result = years.values();
    std.mem.sort(Year, result, {}, struct {
        fn before(_: void, a: Year, b: Year) bool {
            return a.year < b.year;
        }
    }.before);
    return result;
}

/// "2026 · 3 parcelas · R$ 1.169,70": the year, its installments and what they move.
fn yearLabels(context: *const Context, found: *const Transaction, years: []const Year) ![]const dropdowns.Option {
    const options = try context.scratch.alloc(dropdowns.Option, years.len);
    for (years, options) |year, *option| {
        const nouns: [2][]const u8 = if (found.installed())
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
