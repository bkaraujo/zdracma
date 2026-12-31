//! The CPF, which is the login: reading it as typed or pasted, its check digits, and writing it for the screens.
const std = @import("std");

const types = @import("application/access/types.zig");
const Shown = types.Shown;
const cpf_len = types.cpf_len;
const cpf_shown_len = types.cpf_shown_len;

/// `kept` as it is, up to 14: a CPF the server already wrote for the screens.
pub fn of(kept: []const u8) Shown {
    var out: Shown = .{ .len = @intCast(@min(kept.len, cpf_shown_len)) };
    @memcpy(out.bytes[0..out.len], kept[0..out.len]);
    return out;
}

pub fn text(self: *const Shown) []const u8 {
    return self.bytes[0..self.len];
}

fn push(self: *Shown, byte: u8) void {
    self.bytes[self.len] = byte;
    self.len += 1;
}

/// The digits of a CPF typed or pasted with its dots and dash or without them (spaces around aside), into `out`; null
/// when it holds any other character or not 11 digits. The check digits are not looked at (`validCpf`).
pub fn cpfDigits(out: *[cpf_len]u8, typed: []const u8) ?[]const u8 {
    var len: usize = 0;

    const trimmed = @import("application/access/form.zig").trimmed;
    for (trimmed(typed)) |byte| {
        if (byte == '.' or byte == '-') continue;
        if (!std.ascii.isDigit(byte) or len == cpf_len) return null;
        out[len] = byte;
        len += 1;
    }
    return if (len == cpf_len) out[0..len] else null;
}

/// Whether `digits` are a CPF: 11 digits, not all the same, and the two check digits right.
pub fn validCpf(digits: []const u8) bool {
    if (digits.len != cpf_len) return false;
    for (digits) |byte| if (!std.ascii.isDigit(byte)) return false;
    if (std.mem.allEqual(u8, digits, digits[0])) return false;
    return checkDigit(digits[0..9]) == digits[9] and checkDigit(digits[0..10]) == digits[10];
}

/// The check digit after `digits`: the sum of each digit times its weight (from `digits.len + 1` down to 2), times 10,
/// modulo 11, where 10 is 0.
fn checkDigit(digits: []const u8) u8 {
    var sum: usize = 0;
    for (digits, 0..) |byte, at| sum += (byte - '0') * (digits.len + 1 - at);
    return @intCast('0' + (sum * 10 % 11) % 10);
}

/// The login that Entrar takes: a CPF, or the one of the initial administrator or of the test user, by its digits, into
/// `out`.
pub fn signInText(out: *[cpf_len]u8, typed: []const u8) ?[]const u8 {
    const digits = cpfDigits(out, typed) orelse return null;
    const known = std.mem.eql(u8, digits, types.initial_admin_cpf) or std.mem.eql(u8, digits, types.test_cpf);
    return if (validCpf(digits) or known) digits else null;
}

/// The text typed as a CPF, if it is one: its digits, into `out`.
pub fn validCpfText(out: *[cpf_len]u8, typed: []const u8) ?[]const u8 {
    const digits = cpfDigits(out, typed) orelse return null;
    return if (validCpf(digits)) digits else null;
}

/// A login is a CPF, only its digits: so, in the standalone mode, also the name of a role of PostgreSQL with nothing
/// to escape.
pub fn validLogin(login: []const u8) bool {
    return validCpf(login);
}

/// `digits` as the screens show a CPF, `000.000.000-00`.
pub fn shownCpf(digits: []const u8) Shown {
    return typedCpf(digits);
}

/// The CPF of someone else, as the members and the invitations of a ledger show it: `***.000.000-**`; its digits
/// typed with the dots and the dash or without them. Short of 11 digits, as `typedCpf`.
pub fn maskedCpf(kept: []const u8) Shown {
    var digits: [cpf_len]u8 = undefined;
    const found = digitsOf(&digits, kept);
    return written(found, found.len == cpf_len);
}

/// What is typed in a field of CPF, as the field shows it while it is typed or pasted: its digits, up to 11, with the
/// dots and the dash where they go, as far as the digits reach (`123.4`). Anything else typed is left out.
pub fn typedCpf(typed: []const u8) Shown {
    var digits: [cpf_len]u8 = undefined;
    return written(digitsOf(&digits, typed), false);
}

/// The first 11 digits of `typed`, the rest left out.
fn digitsOf(out: *[cpf_len]u8, typed: []const u8) []const u8 {
    var len: usize = 0;
    for (typed) |byte| {
        if (!std.ascii.isDigit(byte)) continue;
        if (len == cpf_len) break;
        out[len] = byte;
        len += 1;
    }
    return out[0..len];
}

/// Up to 11 digits with the dots and the dash before the digits that follow them; masked: only the middle six shown.
fn written(digits: []const u8, masked: bool) Shown {
    var out: Shown = .{};
    for (digits, 0..) |digit, at| {
        if (at == 3 or at == 6) push(&out, '.');
        if (at == 9) push(&out, '-');
        push(&out, if (masked and (at < 3 or at > 8)) '*' else digit);
    }
    return out;
}
