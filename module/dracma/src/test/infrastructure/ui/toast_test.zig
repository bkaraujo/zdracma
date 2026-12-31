const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const gpa = std.testing.allocator;
const io = std.testing.io;
const strings = std.testing.expectEqualStrings;

const events = @import("domain/replication/event.zig");
const stores = @import("infrastructure/persistence/settings_file.zig");
const platforms = @import("infrastructure/ui/platform/app.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const toasts = @import("infrastructure/ui/widgets/toast.zig");
const desks = @import("support/desk.zig");
const Desk = desks.Desk;
const fake = @import("support/fake.zig");

var canvas: fake.Canvas(desks.width, desks.height, desks.width) = .{};

const shown = uis.Id.root.child("toasts");
const page = desks.content.child("notices");
const rows = desks.content.child("screen").child("tree").child("accounts").child("rows").child("rows");
const form = uis.Id.root.child("account").child("card");

test "the notices: past the limit the oldest goes; each goes when its time is over" {
    var list: toasts.Toasts = .{};
    try equal(@as(?i64, null), list.due());
    try equal(@as(?i64, null), list.wake(0));
    list.configure(2, 2, 9);
    try equal(toasts.Place.bottom_right, list.place);
    list.push("um", 0);
    list.push("dois", 500);
    list.push("três", 1000);
    try equal(@as(u8, 2), list.count);
    try strings("dois", list.text(0));
    try equal(@as(?i64, 2500), list.due());
    // The line of the time moves until then; the last frame is when it goes.
    try equal(@as(?i64, 1033), list.wake(1000));
    try equal(@as(?i64, 2500), list.wake(2490));
    list.expire(2500);
    try equal(@as(u8, 1), list.count);
    try strings("três", list.text(0));
    list.push("quatro", 1000);
    list.configure(1, 1, 1);
    try equal(toasts.Place.top_left, list.place);
    try strings("quatro", list.text(0));
    list.expire(5000);
    try equal(@as(u8, 0), list.count);
    // A long time takes no more frames than a short one needs.
    list.configure(60, 1, 1);
    list.push("cinco", 0);
    try equal(@as(?i64, 300), list.wake(0));
}

/// How wide the line of the time of the first notice is drawn, and the part it is drawn in.
fn lineOf(desk: *Desk) ![2]i32 {
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const themes = @import("infrastructure/ui/toolkit/theme.zig");
    const ui = &desk.application.ui;
    const area = ui.area.?;
    try ui.begin(arena.allocator(), area, ui.scale);
    try desk.application.preferences.toasts.describe(ui, themes.of(.light), desk.now);
    var list: @import("infrastructure/ui/gfx/commands.zig").List = .empty;
    try ui.end(&list);
    const part = desk.rect(shown.at(0).child("time").child("left"));
    for (try list.finish()) |command| {
        if (command == .fill and command.fill.rect.x == part.x and command.fill.rect.y == part.y) return .{ command.fill.rect.w, part.w };
    }
    return .{ 0, part.w };
}

test "the line of a notice goes from its whole width to none as its time goes, and takes no room" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    desk.application.preferences.toasts.push("Conta criada", desk.now);
    try desk.draw();
    const card = desk.rect(shown.at(0));
    const whole = try lineOf(&desk);
    try expect(whole[1] > 0);
    try equal(whole[1], whole[0]);
    try desk.wait(1500);
    const half = try lineOf(&desk);
    try expect(@abs(half[0] * 2 - half[1]) <= 1);
    try equal(card, desk.rect(shown.at(0)));
    const line = desk.rect(shown.at(0).child("time").child("left"));
    try expect(line.x > card.x and line.right() < card.right() and line.bottom() < card.bottom());
    try desk.wait(1499);
    try equal(@as(i32, 0), (try lineOf(&desk))[0]);
}

test "a notice keeps up to its room, without cutting a character in two" {
    var list: toasts.Toasts = .{};
    var long: [141]u8 = undefined;
    long[0] = 'a';
    for (0..70) |index| @memcpy(long[1 + 2 * index ..][0..2], "ç");
    list.push(long[1..], 0);
    try equal(@as(usize, toasts.capacity), list.text(0).len);
    list.push(&long, 0);
    try equal(@as(usize, toasts.capacity - 1), list.text(1).len);
    try expect(std.unicode.utf8ValidateSlice(list.text(1)));
}

fn told(payloads: []const events.Payload) ![]const u8 {
    const notices = @import("infrastructure/ui/shell/notices.zig");
    const notice = try notices.Notice.of(payloads);
    return gpa.dupe(u8, notice.text());
}

fn expectTold(expected: []const u8, payloads: []const events.Payload) !void {
    const text = try told(payloads);
    defer gpa.free(text);
    try strings(expected, text);
}

test "what each change says" {
    const ids = @import("domain/shared.zig").id;
    const id: ids.Id = @splat(3);
    const transaction: @FieldType(events.Payload, "transaction_written") = .{ .id = id, .date = .{ .year = 2026, .month = 1, .day = 1 }, .legs = &.{} };
    try expectTold("", &.{});
    try expectTold("Lançamento salvo", &.{ .{ .item_saved = undefined }, .{ .transaction_written = transaction } });
    try expectTold("2 lançamentos importados", &.{ .{ .transaction_written = transaction }, .{ .transaction_written = transaction } });
    try expectTold("Conta inativada", &.{.{ .account_frozen = .{ .id = id, .inactive = true } }});
    try expectTold("Conta reativada", &.{.{ .account_frozen = .{ .id = id, .inactive = false } }});
    try expectTold("Projeto arquivado", &.{.{ .project_archived = .{ .project = id, .on = .{ .year = 2026, .month = 1, .day = 1 } } }});
    try expectTold("Projeto reaberto", &.{.{ .project_archived = .{ .project = id, .on = null } }});
    try expectTold("Posição fechada até 03/2026", &.{.{ .ledger_closed = .{ .period = .{ .year = 2026, .month = 3 } } }});
    try expectTold("Posição reaberta", &.{.{ .ledger_closed = .{ .period = null } }});
    try expectTold("Lançamento excluído", &.{.{ .transaction_deleted = .{ .id = id } }});
    try expectTold("Lançamento descartado", &.{.{ .conflict_discarded = .{ .id = id } }});
    try expectTold("", &.{.{ .ledger_created = .{ .roots = @splat(id) } }});
}

test "a new account shows its notice over the screen, until its time is over" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.chart);
    try desk.expand();
    try equal(@as(u8, 0), desk.application.preferences.toasts.count);
    try desk.click(rows.at(1).at(2).child("add"));
    try desk.click(form.child("name"));
    try desk.write("Poupança");
    try desk.click(form.child("actions").child("save"));
    try strings("Conta criada", desk.application.preferences.toasts.text(0));
    try expect(desk.rect(shown.at(0)).w > 0);
    try desk.check("toast_action", canvas.surface());
    try equal(@as(?i64, 3000), desk.application.preferences.toasts.due());
    try equal(@as(?i64, 33), desk.application.app().wake());
    // The "x" of a notice closes it before its time.
    desk.application.preferences.toasts.push("outro", 0);
    try desk.draw();
    try desk.click(shown.at(1).child("close"));
    try equal(@as(u8, 1), desk.application.preferences.toasts.count);
    try strings("Conta criada", desk.application.preferences.toasts.text(0));
    try desk.wait(3000);
    try equal(@as(u8, 0), desk.application.preferences.toasts.count);
    try equal(@as(i32, 0), desk.rect(shown.at(0)).w);
}

test "Configuração: a time out of range is refused; saved, the notice shows where and as long as was set" {
    var desk: Desk = undefined;
    try desk.init(false);
    defer desk.deinit();
    try desk.application.preferences.load(.{ .io = io, .dir = desk.tmp.dir }, desk.keep.allocator());

    const messages = @import("infrastructure/config/message_files.zig");
    desk.application.catalog = try messages.load(desk.keep.allocator(), io, "application.yaml");
    try desk.draw();
    try desk.click(desks.side.child("footer").child("scheme").child("settings"));
    try strings("3", desk.application.preferences.seconds.slice());
    try desk.click(page.child("seconds"));
    try desk.key(.delete);
    try desk.write("0");
    try desk.click(page.child("actions").child("save"));
    try strings("O tempo de exibição do aviso deve ser de 1 a 60 segundos inteiros", desk.application.preferences.said.text());
    try equal(@as(u8, 0), desk.application.preferences.toasts.count);
    try desk.click(page.child("seconds"));
    try desk.key(.delete);
    try desk.write("2");
    try desk.click(page.child("places").at(0).at(1));
    try desk.click(page.child("limits").at(1));
    try desk.key(.enter);
    try desk.click(page.child("actions").child("save"));
    const list = &desk.application.preferences.toasts;
    try equal(toasts.Place.top_left, list.place);
    try equal(@as(u8, 1), list.count);

    const preferences = @import("infrastructure/ui/screens/form/preferences.zig");
    try strings(preferences.saved, list.text(0));
    try desk.check("settings", canvas.surface());
    const stored = try stores.load(io, desk.tmp.dir, desk.keep.allocator());
    try equal(@as(?u8, 2), stored.values.get(.DURATION_TOAST));
    try equal(@as(?u8, 1), stored.values.get(.TOAST_POSITION));
    try equal(@as(?u8, 1), stored.values.get(.TOAST_LIMIT));
    try desk.wait(2000);
    try equal(@as(u8, 0), list.count);
}

test "Configuração without a folder still applies what was set; a folder that can't be written is said" {
    var desk: Desk = undefined;
    try desk.init(false);
    defer desk.deinit();
    try desk.application.preferences.load(null, desk.keep.allocator());
    desk.application.shell.screen = .settings;
    try desk.draw();
    try desk.click(page.child("seconds"));
    try desk.key(.delete);
    try desk.write("x");
    try desk.click(page.child("actions").child("save"));
    try strings("settings.DURATION_TOAST.range", desk.application.preferences.said.text());
    try desk.click(page.child("seconds"));
    try desk.key(.delete);
    try desk.write("4");
    try desk.click(page.child("limits").at(5));
    try desk.click(page.child("places").at(1).at(5));
    try desk.click(page.child("actions").child("save"));
    try equal(@as(u8, 5), desk.application.preferences.toasts.limit);
    try equal(toasts.Place.bottom, desk.application.preferences.toasts.place);
    try expect(desk.rect(shown.at(0)).w > 0);
    // A folder where the file's name is taken by a folder that is not empty.
    try desk.tmp.dir.createDirPath(io, stores.file_name ++ "/inside");
    desk.application.preferences.folder = .{ .io = io, .dir = desk.tmp.dir };
    try desk.click(page.child("actions").child("save"));
    try strings("Não foi possível gravar a configuração.", desk.application.preferences.said.text());
    // What can't be read is the defaults.
    try desk.application.preferences.load(desk.application.preferences.folder, desk.keep.allocator());
    try equal(@as(u8, 3), desk.application.preferences.toasts.limit);
}

fn nothing(_: *anyopaque, _: std.mem.Allocator, _: platforms.Frame) anyerror![]const @import("infrastructure/ui/gfx/commands.zig").Command {
    return &.{};
}

fn ignore(_: *anyopaque, _: @import("infrastructure/ui/platform/event.zig").Event, _: platforms.Host) anyerror!bool {
    return false;
}

test "an app that never asks for a frame of its own" {
    const app: platforms.App = .{ .context = undefined, .eventFn = ignore, .drawFn = nothing };
    try equal(@as(?i64, null), app.wake());
}
