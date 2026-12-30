//! The administrator mode, a kind of sudo: who may enter it and for how long. Only the CPFs of `dracma.admin.cpfs`
//! (`application.yaml`) and the initial administrator are administrators: nothing in the app makes one. Each entry asks the password again and lasts
//! `sudo_ms` counted from then, never renewed by use; leaving or the end of the session ends it before.
const std = @import("std");

const Refusal = @import("domain/shared/refusal.zig").Refusal;

/// How long the mode lasts by default: 15 minutes.
pub const default_sudo_ms: u64 = 15 * std.time.ms_per_min;

/// Whether `login`, the digits of a CPF, is the initial administrator or one of `admins`, each written with its dots and
/// dash or without them.
pub fn allowed(admins: []const []const u8, login: []const u8) bool {
    const access = @import("domain/access/access.zig");
    if (std.mem.eql(u8, login, access.initial_admin_cpf)) return true;
    for (admins) |admin| {
        var digits: [access.cpf_len]u8 = undefined;
        const cpf = access.cpfDigits(&digits, admin) orelse continue;
        if (std.mem.eql(u8, cpf, login)) return true;
    }
    return false;
}

/// When the mode entered at `now_ms` ends.
pub fn until(now_ms: i64, sudo_ms: u64) i64 {
    return now_ms +| @as(i64, @intCast(@min(sudo_ms, std.math.maxInt(i64))));
}

/// Whether the mode that ends at `until_ms` is on at `now_ms`; 0 is never entered.
pub fn active(until_ms: i64, now_ms: i64) bool {
    return until_ms > now_ms;
}

/// The password asked again: empty is refused before anything checks it.
pub fn checkPassword(password: []const u8) ?Refusal {
    if (password.len == 0) return Refusal.validation("admin.password.empty");
    return null;
}

/// The longest wait after wrong passwords.
pub const max_wait_ms: i64 = 15 * std.time.ms_per_min;

/// The wait after `count` wrong passwords in a row: none up to `max`, then 1 s doubling, up to `max_wait_ms`.
pub fn waitAfter(count: u32, max: u32) i64 {
    if (count < max) return 0;
    const doublings = @min(count - max, 20);
    return @min(@as(i64, std.time.ms_per_s) << @intCast(doublings), max_wait_ms);
}

/// The refusals of the mode.
pub const refused_password = Refusal.rule("admin.password.refused");
pub const required = Refusal.rule("admin.sudo.required");
/// The recalculation of the totals stopped: the ledgers already checked are right.
pub const recount_failed = Refusal.rule("admin.totals.failed");
pub const wait = Refusal.rule("admin.password.wait");
pub const not_admin = Refusal.notFound("admin.not_admin");
