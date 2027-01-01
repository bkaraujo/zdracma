//! The types of `server/sessions`. The functions are in the other files of the directory; a type names the ones that
//! are its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const access = @import("application/access.zig");
const config = @import("config.zig");
const Id = @import("domain/shared.zig").id.Id;
const sessions_of = @import("infrastructure/http/server/sessions/sessions.zig");
const waitings = @import("infrastructure/http/server/sessions/waiting.zig");

/// The longest wait of a login after wrong passwords.
pub const max_wait_ms: i64 = 15 * std.time.ms_per_min;

/// The limits of the sessions; the pause between reloads may change while the server runs (`setReloadPause`).
pub const Settings = struct {
    idle_timeout_ms: u64 = 1_800_000,
    max_failures: u32 = 5,
    /// Logins whose wrong passwords are kept at once: past them the one with the fewest gives its place.
    max_tracked: u32 = 10_000,
    /// Seconds between two reloads (F5) of a session.
    reload_pause_s: u32 = config.default_reload_pause_s,
};

/// Who a session is of, copied out of the table.
pub const Session = struct {
    user: Id,
    login_bytes: [access.login_max]u8 = undefined,
    login_len: usize = 0,
    name_bytes: [4 * access.name_max]u8 = undefined,
    name_len: usize = 0,
    seen_ms: i64 = 0,
    /// May enter the administrator mode (`dracma.admin.cpfs`).
    admin: bool = false,
    /// When the administrator mode ends; 0 while it was never entered.
    sudo_until_ms: i64 = 0,
    /// When it last reloaded (F5); null before the first.
    reloaded_ms: ?i64 = null,

    pub const of = waitings.of;
    pub const login = waitings.login;
    pub const name = waitings.name;
};

/// The wrong passwords of a login: how many, until when it waits, and when they are forgotten.
pub const Failure = struct { count: u32, until_ms: i64, forget_ms: i64 };

/// The SHA-256 of a token: what a session is found by, as the token itself is not kept.
pub const Key = [std.crypto.hash.sha2.Sha256.digest_length]u8;

/// The open sessions and the wrong passwords, in memory only: they end with the server. Safe from any thread.
pub const Sessions = struct {
    gpa: Allocator,
    io: std.Io,
    settings: Settings,
    mutex: std.Io.Mutex = .init,
    open_sessions: std.AutoHashMapUnmanaged(Key, Session) = .empty,
    /// By login; the keys belong to the table.
    failures: std.StringHashMapUnmanaged(Failure) = .empty,

    /// How the sessions are at `now_ms`, for the screen Administração.
    pub const Stats = struct { open: u32 = 0, waiting: u32 = 0, sudo: u32 = 0 };

    pub const init = sessions_of.init;
    pub const deinit = sessions_of.deinit;
    pub const open = sessions_of.open;
    pub const find = sessions_of.find;
    pub const close = sessions_of.close;
    pub const sweep = sessions_of.sweep;
    pub const lookAfter = sessions_of.lookAfter;
    pub const elevate = sessions_of.elevate;
    pub const lower = sessions_of.lower;
    pub const reload = sessions_of.reload;
    pub const reloadPause = sessions_of.reloadPause;
    pub const setReloadPause = sessions_of.setReloadPause;
    pub const stats = sessions_of.stats;
    pub const count = sessions_of.count;
    pub const attempt = sessions_of.attempt;
    pub const forgive = sessions_of.forgive;
    pub const succeeded = sessions_of.succeeded;
};
