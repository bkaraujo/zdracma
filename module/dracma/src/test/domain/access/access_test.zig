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

test "Entrar takes a CPF or the login of the initial administrator, which nobody can register" {
    var out: [access.cpf_len]u8 = undefined;
    try equalText("52998224725", access.signInText(&out, "529.982.247-25").?);
    try equalText(access.initial_admin_cpf, access.signInText(&out, "000.000.000-00").?);
    try equalText(access.test_cpf, access.signInText(&out, "999.999.999-99").?);
    // Nobody registers it, nor invites it.
    try expect(access.validCpfText(&out, "999.999.999-99") == null);
    for ([_][]const u8{ "", "admin", "11111111111", "52998224726" }) |text| try expect(access.signInText(&out, text) == null);
    try expect(!access.validCpf(access.initial_admin_cpf));
}

test "a login is a CPF, its digits only, with both check digits right" {
    for ([_][]const u8{ "52998224725", "11144477735", "39053344705", "98765432100", "12345678909" }) |cpf| {
        try expect(access.validLogin(cpf));
    }
    for ([_][]const u8{ "", "bruno", "5299822472", "529982247250", "52998224715", "52998224726", "11111111111", "5299822472x" }) |login| {
        try expect(!access.validLogin(login));
    }
}

test "a CPF is typed or pasted with its dots and dash or without them" {
    var out: [access.cpf_len]u8 = undefined;
    try equalText("52998224725", access.cpfDigits(&out, " 529.982.247-25 ").?);
    try equalText("52998224725", access.cpfDigits(&out, "52998224725").?);
    try expect(access.cpfDigits(&out, "529 982 247 25") == null);
    try expect(access.cpfDigits(&out, "5299822472") == null);
    try expect(access.cpfDigits(&out, "529982247251") == null);
    try equalText("52998224725", access.validCpfText(&out, "529.982.247-25").?);
    try expect(access.validCpfText(&out, "529.982.247-26") == null);
    try expect(access.validCpfText(&out, "bruno") == null);
}

test "the screens show a CPF formatted, the others masked, and format it while it is typed" {
    const shown = access.shownCpf("52998224725");
    try equalText("529.982.247-25", shown.text());
    const masked = access.maskedCpf("529.982.247-25");
    try equalText("***.982.247-**", masked.text());
    const short = access.maskedCpf("5299");
    try equalText("529.9", short.text());
    for ([_][2][]const u8{ .{ "", "" }, .{ "529", "529" }, .{ "5299", "529.9" }, .{ "5299822", "529.982.2" }, .{ "5299822472", "529.982.247-2" }, .{ "529.982.247-251", "529.982.247-25" }, .{ "a5b2", "52" } }) |case| {
        const typed = access.typedCpf(case[0]);
        try equalText(case[1], typed.text());
    }
    const kept: access.Shown = .of("529.982.247-25 and more");
    try equalText("529.982.247-25", kept.text());
}

test "the forms of access refuse what need not go to the database" {
    try equalText("access.sign_in.empty", key(access.checkSignIn("  ", "x")));
    try equalText("access.sign_in.empty", key(access.checkSignIn("52998224725", "")));
    try expect(access.checkSignIn("52998224725", "x") == null);

    const good: access.NewUser = .{ .login = "52998224725", .name = " Bruno ", .password = "segredo123", .repeat = "segredo123" };
    try expect(access.checkNewUser(good) == null);
    var user = good;
    user.name = " ";
    try equalText("access.name.required", key(access.checkNewUser(user)));
    user.name = "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn";
    try equalText("access.name.long", key(access.checkNewUser(user)));
    // In characters, not in bytes.
    user.name = "ã" ++ "ççççççççççççççççççççççççççççççççççççççççççççççççççççççççççççççççççççççççççççççç";
    try expect(access.checkNewUser(user) == null);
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
    try expect(access.checkLedgerName("çççççççççççççççççççççççççççççççççççççççççççççççççççççççççççç", &.{}) == null);
    try equalText("access.ledger.name.taken", key(access.checkLedgerName(" casa", &.{"Casa"})));
    try expect(access.checkLedgerName("Viagem", &.{"Casa"}) == null);
}

test "an invitation names a CPF and never gives the owner, and removal asks the name again" {
    try equalText("access.invite.login", key(access.checkInvite(" ", .editor)));
    try equalText("access.invite.role", key(access.checkInvite("11144477735", .owner)));
    try expect(access.checkInvite("11144477735", .reader) == null);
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

    const Kind = @import("domain/shared.zig").refusal.Kind;
    try equal(Kind.not_found, reader.check(outro, .read).?.kind);
    try expect(reader.check(casa, .read) == null);
    const refused = reader.check(casa, .write).?;
    try equal(Kind.rule, refused.kind);
    try expect((access.Actor{ .user = user, .ledger = casa, .role = .owner }).check(casa, .manage) == null);
}
