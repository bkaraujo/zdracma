//! The migrations of the database of `dracma`, in the order they run: each one a script of `V<version>__<name>.sql`
//! beside this file, compiled into the binary. A migration already run never changes: a change is a new one at the end.
//! What has run is kept in `app.migration` (the `migrator` makes it), with the checksum of its script.
const std = @import("std");

/// One script, as `app.migration` names it: `name` is the one of its file, between the version and `.sql`.
pub const Migration = struct { version: u32, name: []const u8, script: []const u8 };

/// Every migration this binary knows, by version, none skipped: `plan` compares them by position with the ones run.
pub const all = [_]Migration{
    .{ .version = 1, .name = "app", .script = @embedFile("V001__app.sql") },
    .{ .version = 2, .name = "finance", .script = @embedFile("V002__finance.sql") },
    .{ .version = 3, .name = "access", .script = @embedFile("V003__access.sql") },
    .{ .version = 4, .name = "legacy", .script = @embedFile("V004__legacy.sql") },
    .{ .version = 5, .name = "server", .script = @embedFile("V005__server.sql") },
    .{ .version = 6, .name = "version", .script = @embedFile("V006__version.sql") },
    .{ .version = 7, .name = "cpf", .script = @embedFile("V007__cpf.sql") },
    .{ .version = 8, .name = "split", .script = @embedFile("V008__split.sql") },
    .{ .version = 9, .name = "order", .script = @embedFile("V009__order.sql") },
    .{ .version = 10, .name = "installment", .script = @embedFile("V010__installment.sql") },
    .{ .version = 11, .name = "signup_code", .script = @embedFile("V011__signup_code.sql") },
    .{ .version = 12, .name = "totals", .script = @embedFile("V012__totals.sql") },
    .{ .version = 13, .name = "server_setting", .script = @embedFile("V013__server_setting.sql") },
    .{ .version = 14, .name = "month_summary", .script = @embedFile("V014__month_summary.sql") },
    .{ .version = 15, .name = "rule_fields", .script = @embedFile("V015__rule_fields.sql") },
};

/// The SHA-256 of the script, in hexadecimal: what tells a script changed after it ran.
pub fn checksum(script: []const u8) [64]u8 {
    var digest: [std.crypto.hash.sha2.Sha256.digest_length]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(script, &digest, .{});
    return std.fmt.bytesToHex(digest, .lower);
}
