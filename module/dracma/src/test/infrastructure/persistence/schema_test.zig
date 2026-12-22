//! The migrations, the plan of which run, the claim and the new user, without a server: what they decide and the SQL they
//! send. Against a live PostgreSQL: `src/test/database.zig`.
const std = @import("std");

const migrations = @import("infrastructure/persistence/schema/migrations.zig");
const plan = @import("infrastructure/persistence/schema/plan.zig");
const provisioning = @import("infrastructure/persistence/schema/provisioning.zig");

test "the migrations go up one by one, from 1, each with its script" {
    for (migrations.all, 1..) |migration, version| {
        try std.testing.expectEqual(version, migration.version);
        try std.testing.expect(migration.name.len > 0);
        try std.testing.expect(migration.script.len > 0);
        try std.testing.expect(std.mem.indexOfScalar(u8, migration.script, 0) == null);
    }
}

test "the schemas keep personalization and money apart" {
    try std.testing.expect(std.mem.indexOf(u8, migrations.all[0].script, "finance.") == null);
    try std.testing.expect(std.mem.indexOf(u8, migrations.all[1].script, "create table app.") == null);
}

test "every table of the ledger is behind the wall" {
    const finance = migrations.all[1].script;
    var tables = std.mem.splitSequence(u8, finance, "create table finance.");
    _ = tables.next();
    var walled: usize = 0;
    while (tables.next()) |rest| {
        const end = std.mem.indexOfScalar(u8, rest, ' ') orelse return error.NoName;
        const name = rest[0..end];
        if (std.mem.indexOf(u8, rest, "cod_ledger") == null and !std.mem.eql(u8, name, "ledger")) return error.WithoutLedger;
        var quoted: [64]u8 = undefined;
        const pattern = try std.fmt.bufPrint(&quoted, "'{s}'", .{name});
        const listed = std.mem.indexOf(u8, finance, pattern) != null;
        const own = try std.fmt.bufPrint(&quoted, "table finance.{s} enable row level security", .{name});
        if (!listed and std.mem.indexOf(u8, finance, own) == null) return error.NotWalled;
        walled += 1;
    }
    try std.testing.expectEqual(13, walled);
}

test "the checksum is the SHA-256 of the script" {
    const sum = migrations.checksum("abc");
    try std.testing.expectEqualStrings("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", &sum);
}

/// The first `count` migrations as the database keeps them once they ran; the checksums live in `sums`.
fn applied(comptime count: usize, sums: *[count][64]u8) [count]plan.Applied {
    var result: [count]plan.Applied = undefined;
    for (&result, sums, 0..) |*ran, *sum, at| {
        sum.* = migrations.checksum(migrations.all[at].script);
        ran.* = .{ .version = migrations.all[at].version, .checksum = sum };
    }
    return result;
}

test "runs what the database has not run, in order" {
    try std.testing.expectEqual(migrations.all.len, (try plan.pending(&.{}, &migrations.all)).len);
    var sums: [migrations.all.len][64]u8 = undefined;
    const first = applied(1, sums[0..1]);
    const rest = try plan.pending(&first, &migrations.all);
    try std.testing.expectEqual(migrations.all.len - 1, rest.len);
    try std.testing.expectEqual(2, rest[0].version);
    const every = applied(migrations.all.len, &sums);
    try std.testing.expectEqual(0, (try plan.pending(&every, &migrations.all)).len);
}

test "refuses a database of a newer dracma, or one whose migrations changed" {
    var more: [migrations.all.len + 1]plan.Applied = undefined;
    for (&more, 0..) |*ran, at| ran.* = .{ .version = @intCast(at + 1), .checksum = "" };
    try std.testing.expectError(plan.Error.MigrationUnknown, plan.pending(&more, &migrations.all));

    try std.testing.expectError(plan.Error.MigrationUnknown, plan.pending(&.{.{ .version = 7, .checksum = "" }}, &migrations.all));
    var sums: [2][64]u8 = undefined;
    var skipped = applied(2, &sums);
    skipped[1].version = 1;
    try std.testing.expectError(plan.Error.MigrationChanged, plan.pending(&skipped, &migrations.all));
    var changed = applied(1, sums[0..1]);
    changed[0].checksum = "0000";
    try std.testing.expectError(plan.Error.MigrationChanged, plan.pending(&changed, &migrations.all));
}

test "the claim is taken alone by standalone and shared by the servers" {
    const claim = @import("infrastructure/persistence/schema/claim.zig");
    try std.testing.expect(std.mem.indexOf(u8, claim.statement(.exclusive), "_shared") == null);
    try std.testing.expect(std.mem.indexOf(u8, claim.statement(.shared), "_shared") != null);
    try claim.granted("t");
    try std.testing.expectError(claim.Error.DatabaseInUse, claim.granted("f"));
    try std.testing.expectError(claim.Error.BadRow, claim.granted(null));
    try std.testing.expectError(claim.Error.BadRow, claim.granted("true"));
    try std.testing.expectError(claim.Error.BadRow, claim.granted("x"));
}

test "a login is a name of role that needs no escape" {
    try std.testing.expect(provisioning.validLogin("bruno"));
    try std.testing.expect(provisioning.validLogin("_ana_2"));
    try std.testing.expect(!provisioning.validLogin(""));
    try std.testing.expect(!provisioning.validLogin("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"));
    try std.testing.expect(!provisioning.validLogin("pg_signal"));
    try std.testing.expect(!provisioning.validLogin("dracma_user"));
    try std.testing.expect(!provisioning.validLogin("2bruno"));
    try std.testing.expect(!provisioning.validLogin("Bruno"));
    try std.testing.expect(!provisioning.validLogin("bru\"no"));
}

test "the role keeps the verifier, never the password" {
    var out: [256]u8 = undefined;
    const statement = try provisioning.roleStatement(&out, "bruno", "SCRAM-SHA-256$4096:c2FsdA==$a:b");
    try std.testing.expectEqualStrings("create role \"bruno\" login password 'SCRAM-SHA-256$4096:c2FsdA==$a:b' in role dracma_user", statement);
    try std.testing.expectError(provisioning.Error.BadLogin, provisioning.roleStatement(&out, "x;drop", "v"));
    try std.testing.expectError(provisioning.Error.BadLogin, provisioning.roleStatement(&out, "bruno", "v'; drop"));
}
