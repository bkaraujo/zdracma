const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;

const stores = @import("domain/ledger.zig").projects;
const ids = @import("domain/shared.zig").id;
const projects = @import("infrastructure/ui/screens/form/projects.zig");
const uis = @import("infrastructure/ui/toolkit.zig").ui;
const desks = @import("support/desk.zig");
const Desk = desks.Desk;
const fake = @import("support/fake.zig");

var canvas: fake.Canvas(desks.width, desks.height, desks.width) = .{};

const body = desks.content.child("screen").child("body");
const aside = body.child("aside");
const groups = aside.child("groups");
const detail = body.child("detail");
const head = detail.child("head");

fn state(desk: *Desk) *projects.Projects {
    return &desk.application.screens.projects;
}

fn store(desk: *Desk) *const stores.Projects {
    return &desk.application.book.?.ledger().projects;
}

fn chosenName(desk: *Desk) []const u8 {
    return store(desk).projects.get(state(desk).chosen.?).?.name;
}

test "projects: the groups at the side, one open, and the project chosen with its groups and items" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.projects);
    try desk.check("projects", canvas.surface());
    try std.testing.expectEqualStrings("Cozinha nova", chosenName(&desk));
    try expect(desk.rect(detail.child("by_item").child("items")).w > 0);
}

const items = detail.child("by_item").child("items").child("rows").child("rows");
const shelf = aside.child("shelf");
const archiving = uis.Id.root.child("archive").child("card");
const project_dialog = uis.Id.root.child("project").child("card");
const group_dialog = uis.Id.root.child("group").child("card");
const item_dialog = uis.Id.root.child("item").child("card");

fn hover(desk: *Desk, id: uis.Id) !void {
    const where = desk.rect(id);
    try desk.event(.{ .pointer_motion = .{ .x = where.x + 4, .y = where.y + 4 } });
    try desk.draw();
}

test "a group opens alone and closes; its projects are chosen with a click" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.projects);
    try desk.click(groups.at(1).child("toggle"));
    try expect(desk.rect(groups.at(0).child("projects")).w == 0);
    try desk.click(groups.at(1).child("projects").at(0));
    try std.testing.expectEqualStrings("Férias de julho", chosenName(&desk));
    try desk.click(groups.at(1).child("toggle"));
    try expect(state(&desk).opened == null);
    try hover(&desk, groups.at(0).child("toggle"));
    try desk.click(groups.at(0).child("toggle"));
    try hover(&desk, groups.at(0).child("projects").at(0));
    try expect(desk.rect(groups.at(0).child("projects").at(0)).w > 0);
}

test "the search of the projects is at the side, over the list, and filters it as it is typed" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.projects);
    try expect(desk.rect(desks.tools.child("find")).w == 0);
    try desk.click(groups.at(1).child("toggle"));
    try expect(desk.rect(groups.at(1).child("projects").at(0)).w > 0);
    try desk.click(aside.child("search"));
    try desk.write("zzz");
    try std.testing.expectEqualStrings("zzz", state(&desk).filter.slice());
    try expect(desk.rect(groups.at(1).child("projects").at(0)).w == 0);
    try desk.key(.escape);
    try std.testing.expectEqualStrings("", state(&desk).filter.slice());
    try expect(desk.rect(groups.at(1).child("projects").at(0)).w > 0);
}

test "arquivar asks first, then the project is read only and out of the main list until reopened" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.projects);
    const id = state(&desk).chosen.?;
    try desk.click(head.child("archive"));
    try expect(state(&desk).archive.confirming != null);
    try desk.key(.escape);
    try expect(state(&desk).archive.confirming == null);
    try desk.click(head.child("archive"));
    try desk.click(archiving.child("actions").child("cancel"));
    try expect(state(&desk).archive.confirming == null);
    try desk.click(head.child("archive"));
    try desk.check("projects_archive", canvas.surface());
    try desk.click(archiving.child("actions").child("save"));
    try expect(store(&desk).isArchived(id));
    try expect(desk.rect(groups.at(0).child("projects").at(0)).w == 0);
    try desk.check("projects_archived", canvas.surface());
    try desk.click(items.at(0));
    try expect(state(&desk).said.len > 0);
    try expect(!state(&desk).item.open);
    try desk.click(head.child("reopen"));
    try expect(!store(&desk).isArchived(id));
    try equal(@as(usize, 0), state(&desk).said.len);
}

test "with every project archived none is chosen; the archived ones are behind their toggle" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.projects);
    for (0..2) |_| {
        state(&desk).chosen = null;
        try desk.draw();
        try desk.click(head.child("archive"));
        try desk.click(archiving.child("actions").child("save"));
    }
    state(&desk).chosen = @splat(7);
    try desk.draw();
    try expect(state(&desk).chosen == null);
    try expect(desk.rect(body.child("none")).w > 0);
    try desk.click(shelf.child("toggle"));
    try expect(desk.rect(shelf.child("projects").at(0)).w == 0);
    try desk.click(shelf.child("toggle"));
    try desk.click(shelf.child("projects").at(0));
    try expect(state(&desk).chosen != null);
    try expect(desk.rect(head.child("reopen")).w > 0);
}

test "novo projeto, editar, novo grupo and the items of a project, with what each refuses" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.projects);
    try desk.click(desks.tools.child("action"));
    const form = &state(&desk).project;
    try expect(form.open and form.group != null);
    try desk.click(project_dialog.child("actions").child("save"));
    try expect(form.said.len > 0);
    try desk.key(.escape);
    try expect(!form.open);
    try desk.click(desks.tools.child("action"));
    try desk.click(project_dialog.child("name"));
    try desk.write("Reforma");
    try desk.click(project_dialog.child("groups").child("none"));
    try desk.check("projects_form", canvas.surface());
    try desk.click(project_dialog.child("actions").child("save"));
    try std.testing.expectEqualStrings("Reforma", chosenName(&desk));
    try expect(desk.rect(aside.child("loose").at(0)).w > 0);
    try desk.click(head.child("edit"));
    try desk.click(project_dialog.child("groups").at(0));
    try desk.click(project_dialog.child("name"));
    try desk.key(.enter);
    try expect(!form.open);
    try expect(store(&desk).projects.get(state(&desk).chosen.?).?.group != null);
    try desk.click(aside.child("head").child("new_group"));
    try desk.click(group_dialog.child("actions").child("cancel"));
    try expect(!state(&desk).group.open);
    try desk.click(aside.child("head").child("new_group"));
    try desk.key(.escape);
    try desk.click(aside.child("head").child("new_group"));
    try desk.click(group_dialog.child("name"));
    try desk.key(.enter);
    try expect(state(&desk).group.said.len > 0);
    try desk.click(group_dialog.child("name"));
    try desk.write("Lazer");
    try desk.click(group_dialog.child("actions").child("save"));
    try equal(@as(usize, 3), store(&desk).groups.count());
    try desk.click(head.child("add"));
    try desk.key(.escape);
    try expect(!state(&desk).item.open);
    try desk.click(head.child("add"));
    try desk.click(item_dialog.child("description"));
    try desk.key(.enter);
    try expect(state(&desk).item.said.len > 0);
    try desk.click(item_dialog.child("description"));
    try desk.write("Piso");
    try expect(state(&desk).item.said.len == 0);
    try desk.click(item_dialog.child("accounts").at(0));
    try desk.click(item_dialog.child("value"));
    try desk.write("100");
    try desk.check("projects_item", canvas.surface());
    try desk.key(.enter);
    try expect(!state(&desk).item.open);
    try desk.click(items.at(0));
    try expect(state(&desk).item.editing != null);
    try desk.click(item_dialog.child("actions").child("save"));
    try expect(!state(&desk).item.open);
    try equal(@as(i64, 100), store(&desk).items.values()[store(&desk).items.count() - 1].expected.cents);
    try desk.click(head.child("edit"));
    try desk.click(project_dialog.child("groups").child("none"));
    try desk.click(project_dialog.child("actions").child("save"));
    try desk.click(head.child("archive"));
    try desk.click(archiving.child("actions").child("save"));
    try expect(desk.rect(shelf.child("projects").at(0)).w > 0);
}

test "an item that used more than it expects leaves a negative saldo" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.projects);
    try desk.click(items.at(0));
    try desk.click(item_dialog.child("value"));
    try desk.key(.backspace);
    try desk.key(.enter);
    try expect(!state(&desk).item.open);
    try desk.check("projects_negative", canvas.surface());
}

test "an entry the domain refuses writes nothing" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.projects);
    const book = &desk.application.book.?;

    const entries = @import("domain/projects.zig").entry;
    const change: entries.Change = .{ .update = .{ .id = @splat(9), .description = null, .legs = &.{}, .source = .{ .random = book.io } } };

    const actions = @import("infrastructure/ui/shell.zig").actions;
    try expect(try actions.enter(book, std.testing.allocator, .{ .change = change }) != null);
}
