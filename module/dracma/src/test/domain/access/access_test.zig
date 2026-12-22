const std = @import("std");
const equal = std.testing.expectEqual;
const equalText = std.testing.expectEqualStrings;
const expect = std.testing.expect;

const access = @import("domain/access/access.zig");

fn key(refused: anytype) []const u8 {
    return if (refused) |found| found.key else "";
}

test "a role says its name, its code and whether it writes" {
    try equalText("Dono", access.Role.owner.name());
    try equalText("Editor", access.Role.editor.name());
    try equalText("Leitor", access.Role.reader.name());
    for (std.enums.values(access.Role)) |role| try equal(role, access.Role.ofCode(role.code()).?);
    try expect(access.Role.ofCode("ADMIN") == null);
    try expect(access.Role.owner.writes() and access.Role.editor.writes() and !access.Role.reader.writes());
    try equal(@as(usize, 2), access.invitable.len);
}

test "the menu shows the first name" {
    try equalText("Bruno", access.firstName(" Bruno Araújo "));
    try equalText("Ana", access.firstName("Ana"));
}

test "a login is the name of a role written as it is" {
    try expect(access.validLogin("bruno_2"));
    try expect(access.validLogin("_x"));
    for ([_][]const u8{ "", "Bruno", "2bruno", "bru-no", "pg_x", "dracma_user", "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" }) |login| {
        try expect(!access.validLogin(login));
    }
}

test "the forms of access refuse what need not go to the database" {
    try equalText("access.sign_in.empty", key(access.checkSignIn("  ", "x")));
    try equalText("access.sign_in.empty", key(access.checkSignIn("bruno", "")));
    try expect(access.checkSignIn("bruno", "x") == null);

    const good: access.NewUser = .{ .login = "bruno", .name = " Bruno ", .password = "segredo123", .repeat = "segredo123" };
    try expect(access.checkNewUser(good) == null);
    var user = good;
    user.login = "Bruno";
    try equalText("access.login.invalid", key(access.checkNewUser(user)));
    user = good;
    user.name = " ";
    try equalText("access.name.required", key(access.checkNewUser(user)));
    user.name = "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn";
    try equalText("access.name.long", key(access.checkNewUser(user)));
    user = good;
    user.password = "curta";
    try equalText("access.password.short", key(access.checkNewUser(user)));
    user = good;
    user.repeat = "segredo124";
    try equalText("access.password.repeat", key(access.checkNewUser(user)));
}

test "a ledger name is filled, short and not one of the others" {
    try equalText("access.ledger.name.required", key(access.checkLedgerName(" ", &.{})));
    try equalText("access.ledger.name.long", key(access.checkLedgerName("nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn", &.{})));
    try equalText("access.ledger.name.taken", key(access.checkLedgerName(" casa", &.{"Casa"})));
    try expect(access.checkLedgerName("Viagem", &.{"Casa"}) == null);
}

test "an invitation names a login and never gives the owner, and removal asks the name again" {
    try equalText("access.invite.login", key(access.checkInvite(" ", .editor)));
    try equalText("access.invite.role", key(access.checkInvite("ana", .owner)));
    try expect(access.checkInvite("ana", .reader) == null);
    try equalText("access.ledger.confirm", key(access.checkRemoval("Casa", "casa")));
    try expect(access.checkRemoval("Casa", " Casa ") == null);
}

test "a role allows to read, to write or to manage" {
    try expect(access.Role.reader.allows(.read) and !access.Role.reader.allows(.write) and !access.Role.reader.allows(.manage));
    try expect(access.Role.editor.allows(.write) and !access.Role.editor.allows(.manage));
    try expect(access.Role.owner.allows(.manage));
}

test "an actor does in its ledger only what its role allows" {
    const casa: [16]u8 = @splat(1);
    const outro: [16]u8 = @splat(2);
    const user: [16]u8 = @splat(3);
    try equalText("access.denied", key((access.Actor{ .user = user }).check(casa, .read)));
    try equalText("access.denied", key((access.Actor{ .user = user, .ledger = casa }).check(casa, .read)));
    const reader: access.Actor = .{ .user = user, .ledger = casa, .role = .reader };

    const Kind = @import("domain/shared/refusal.zig").Kind;
    try equal(Kind.not_found, reader.check(outro, .read).?.kind);
    try expect(reader.check(casa, .read) == null);
    const refused = reader.check(casa, .write).?;
    try equal(Kind.rule, refused.kind);
    try expect((access.Actor{ .user = user, .ledger = casa, .role = .owner }).check(casa, .manage) == null);
}
