//! The types of `screens/admin/admin`. The functions are in the other files of the directory; a type names the ones
//! that are its methods.
const std = @import("std");

const facades = @import("application/admin.zig");
const health = @import("application/admin.zig").health;
const messages = @import("domain/shared.zig").messages;
const gates = @import("infrastructure/ui/screens/access/gate.zig");
const administration = @import("infrastructure/ui/screens/admin/admin/administration.zig");
const maintenances = @import("infrastructure/ui/screens/admin/maintenance.zig");
const requests = @import("infrastructure/ui/screens/admin/requests.zig");
const dropdowns = @import("infrastructure/ui/widgets.zig").dropdown;
const editors = @import("infrastructure/ui/widgets.zig").editor;
const toasts = @import("infrastructure/ui/widgets.zig").toast;

/// How often the health is read again while the screen shows it.
pub const refresh_ms = 5_000;

/// Where the screen is: not asked yet, out of the mode, asking the password, in the mode, or after it ended.
pub const Phase = enum { unknown, locked, asking, on, expired };

// fields: 25
pub const Administration = struct {
    facade: facades.AdminFacade,
    lanes: requests.Lanes = .{},
    /// The one thing asked for at a time, and the mode being left.
    asking: requests.Asking,
    leaving: requests.Asking,
    /// The code of Criar usuário being made, apart from `asking`: the health reads on while it is.
    coding: requests.Asking,
    phase: Phase = .unknown,
    /// Where Cancelar of the dialog goes back to.
    back: Phase = .locked,
    /// Whose health it is, as the dialog says it: the server, or this computer (standalone).
    target: []const u8 = messages.text("admin.ui.sudo.target"),
    /// The time of the frame when the mode ends.
    until_ms: i64 = 0,
    /// When it ends, `HH:MM`, as the facade tells it.
    until: gates.Kept(8) = .{},
    /// How long an entry lasts.
    lasts_ms: u64 = 0,
    password: editors.Editor,
    said: toasts.Note = .{},
    /// What could not be read.
    failed: toasts.Note = .{},
    /// The session ended on the server: the app goes back to Entrar.
    expired: bool = false,
    /// Atualizar was pressed: the health is read at the start of the next pass, as the texts of this one are of the last.
    asked: bool = false,
    /// The report shown, in an arena of its own; read again every `refresh_ms`.
    arena: std.heap.ArenaAllocator,
    report: ?health.Report = null,
    read_ms: i64 = 0,
    level: dropdowns.Dropdown,
    /// The level shown: an index of `levels`.
    chosen: usize = 0,
    offset: i32 = 0,
    signup: @import("infrastructure/ui/screens/admin/signup.zig").Signup,
    pause: @import("infrastructure/ui/screens/admin/pause.zig").Pause,
    maintenance: maintenances.Maintenance,

    pub const init = administration.init;
    pub const deinit = administration.deinit;
    pub const reset = administration.reset;
    pub const wake = administration.wake;
    pub const over = administration.over;
    pub const kept = administration.kept;
    pub const ask = administration.ask;
    pub const settle = administration.settle;
    pub const ended = administration.ended;
};
