//! Which migrations run, from the ones the database says have run: those after the last of them, once each one that ran is
//! the same migration, with the same script, as the one this binary has at its place.
const std = @import("std");

const migrations = @import("infrastructure/persistence/schema/migrations.zig");

/// A migration that ran, as `app.migration` keeps it.
pub const Applied = struct { version: u32, checksum: []const u8 };

/// Why the migrations that ran do not match the ones of this binary: nothing runs then.
pub const Error = error{
    /// The database ran a migration this binary does not have: it is of a newer `dracma`.
    MigrationUnknown,
    /// A migration that ran was changed afterwards, or the ones that ran skip one.
    MigrationChanged,
};

/// The migrations of `known` still to run, in order. `applied` comes ordered by version.
pub fn pending(applied: []const Applied, known: []const migrations.Migration) Error![]const migrations.Migration {
    if (applied.len > known.len) return Error.MigrationUnknown;
    for (applied, known[0..applied.len]) |ran, migration| {
        if (ran.version > migration.version) return Error.MigrationUnknown;
        if (ran.version != migration.version) return Error.MigrationChanged;
        const expected = migrations.checksum(migration.script);
        if (!std.mem.eql(u8, ran.checksum, &expected)) return Error.MigrationChanged;
    }
    return known[applied.len..];
}
