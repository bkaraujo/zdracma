//! The types of `screens/access/gate`. The functions are in the other files of the directory; a type names the ones
//! that are its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const access = @import("application/access.zig");
const i18n = @import("commons/i18n.zig");
const Id = @import("domain/shared.zig").id.Id;
const forms_of = @import("infrastructure/ui/screens/access/gate/forms.zig");
const gates = @import("infrastructure/ui/screens/access/gate/gate.zig");
const members = @import("infrastructure/ui/screens/access/members.zig");
const requests = @import("infrastructure/ui/screens/access/requests.zig");
const runners = @import("infrastructure/ui/shell.zig").runner;
const themes = @import("infrastructure/ui/toolkit.zig").theme;
const uis = @import("infrastructure/ui/toolkit.zig").ui;
const editors = @import("infrastructure/ui/widgets.zig").editor;
const toasts = @import("infrastructure/ui/widgets.zig").toast;

/// Where the gate is: a form of its own, the window to itself; `open`, the shell on the ledger.
pub const Phase = enum { sign_in, create_user, choose, open };

/// What a screen of access gets on a frame.
pub const Here = struct {
    ui: *uis.Ui,
    theme: *const themes.Theme,
    scratch: Allocator,
    catalog: ?i18n.Catalog,
    toasts: *toasts.Toasts,
    now: i64,

    pub const tell = gates.tell;
    pub const told = gates.told;
    pub const said = gates.said;
};

/// A text kept from one frame to the next, up to `size` bytes.
pub fn Kept(comptime size: usize) type {
    return struct {
        buffer: [size]u8 = undefined,
        len: usize = 0,

        const Self = @This();

        pub fn set(self: *Self, value: []const u8) void {
            self.len = @min(value.len, size);
            @memcpy(self.buffer[0..self.len], value[0..self.len]);
        }

        pub fn text(self: *const Self) []const u8 {
            return self.buffer[0..self.len];
        }
    };
}

/// The ledger open, as the menu names it.
pub const Opened = struct { id: Id, name: Kept(4 * access.ledger_name_max) = .{}, role: access.Role };

/// The lists of the screens of access, in an arena of their own, read again when `stale`.
pub const Lists = struct {
    arena: std.heap.ArenaAllocator,
    stale: bool = true,
    /// F5 on Escolher livro: said once they are read.
    asked: bool = false,
    /// The lists could not be read: the screen says it, and shows none.
    failed: bool = false,
    /// They could not because the session is over: the window goes back to Entrar.
    expired: bool = false,
    ledgers: []const access.Ledger = &.{},
    invitations: []const access.Invitation = &.{},
    members: []const access.Member = &.{},
    pending: []const access.Pending = &.{},
};

/// The forms of Entrar, Criar usuário and Novo livro.
pub const Forms = struct {
    login: editors.Editor,
    password: editors.Editor,
    new_login: editors.Editor,
    new_code: editors.Editor,
    new_name: editors.Editor,
    new_password: editors.Editor,
    repeat: editors.Editor,
    ledger: editors.Editor,

    pub const init = forms_of.init;
    pub const deinit = forms_of.deinit;
    pub const empty = forms_of.empty;
    pub const forget = forms_of.forget;
};

/// The state of the gate, kept while the window is open: who is signed in, the ledger open (null until one is) and
/// what the screens of access keep. `deinit` closes a session still open.
pub const Gate = struct {
    facade: access.AccessFacade,
    /// Where the facade is asked; none, and it is asked at once.
    runner: ?*runners.Runner = null,
    /// Where the lists are read, over a connection that only reads; none, and they are read as the rest is asked.
    reads: ?*runners.Runner = null,
    reader: ?access.AccessFacade = null,
    /// The one thing asked for at a time, the lists being read, and the session being closed.
    asking: requests.Asking,
    reading: requests.Reading,
    leaving: requests.Asking,
    phase: Phase = .sign_in,
    /// Another `dracma` uses the database: nothing can be done until it lets go.
    busy: bool = false,
    /// The server cannot be reached: nothing can be done until it answers.
    offline: bool = false,
    /// The server of the client mode, as Entrar names it when it cannot be reached.
    server: []const u8 = "",
    /// The CPF of the user of the session, as the screens show it.
    login: Kept(access.cpf_shown_len) = .{},
    name: Kept(4 * access.name_max) = .{},
    /// The user of the session may enter the administrator mode.
    admin: bool = false,
    ledger: ?Opened = null,
    forms: Forms,
    /// What the form on the window refused.
    said: toasts.Note = .{},
    lists: Lists,
    /// Livro e membros.
    membership: members.Membership,
    /// How far Escolher livro is scrolled.
    offset: i32 = 0,

    pub const init = gates.init;
    pub const unasked = gates.unasked;
    pub const probe = gates.probe;
    pub const reached = gates.reached;
    pub const ask = gates.ask;
    pub const settle = gates.settle;
    pub const stopped = gates.stopped;
    pub const deinit = gates.deinit;
    pub const opened = gates.opened;
    pub const signed = gates.signed;
    pub const brand = gates.brand;
    pub const choose = gates.choose;
    pub const refuse = gates.refuse;
    pub const signOut = gates.signOut;
    pub const expire = gates.expire;
    pub const reload = gates.reload;
    pub const refresh = gates.refresh;
    pub const open = gates.open;
    pub const build = gates.build;
};
