// imports: 13
//! The gate of the standalone mode, after the prototype: before the menu, the window shows Entrar (or Criar usuário),
//! then Escolher livro; once a ledger is chosen, the shell opens on it. The user of the session and the ledger open
//! are kept here, and so are the lists of the screens of access, read again only when something changed.
const std = @import("std");
const Allocator = std.mem.Allocator;

const i18n = @import("commons/i18n.zig");
const access = @import("domain/access/access.zig");
const Id = @import("domain/shared/id.zig").Id;
const Refusal = @import("domain/shared/refusal.zig").Refusal;
const members = @import("infrastructure/ui/screens/access/members.zig");
const facades = @import("infrastructure/ui/screens/facade/access_facade.zig");
const lines = @import("infrastructure/ui/screens/form/preferences.zig");
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const editors = @import("infrastructure/ui/widgets/editor.zig");
const toasts = @import("infrastructure/ui/widgets/toast.zig");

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

    /// `text` as a notice of what was done.
    pub fn tell(self: Here, comptime format: []const u8, args: anytype) void {
        var buffer: [toasts.capacity]u8 = undefined;
        const text = std.fmt.bufPrint(&buffer, format, args) catch buffer[0..];
        self.toasts.push(text, self.now);
    }

    /// The text of a refusal, from the catalog (its key without it).
    pub fn said(self: Here, refused: Refusal) ![]const u8 {
        const catalog = self.catalog orelse return refused.key;
        var out: std.Io.Writer.Allocating = .init(self.scratch);
        try refused.render(&out.writer, catalog, .pt_BR);
        return out.written();
    }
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

    fn init(gpa: Allocator) Forms {
        var forms: Forms = undefined;
        inline for (@typeInfo(Forms).@"struct".field_names) |name| @field(forms, name) = .init(gpa);
        forms.ledger.limit = access.ledger_name_max * 4;
        return forms;
    }

    fn deinit(self: *Forms) void {
        inline for (@typeInfo(Forms).@"struct".field_names) |name| @field(self, name).deinit();
    }

    fn empty(self: *Forms) void {
        inline for (@typeInfo(Forms).@"struct".field_names) |name| @field(self, name).clear();
    }

    /// No password stays in memory once it was sent.
    pub fn forget(self: *Forms) void {
        self.password.clear();
        self.new_password.clear();
        self.repeat.clear();
    }
};

/// The session ended on the server.
pub const expired_key = "access.session.expired";

pub const Gate = struct {
    facade: facades.AccessFacade,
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
    said: lines.Line = .{},
    lists: Lists,
    /// Livro e membros.
    membership: members.Membership,
    /// How far Escolher livro is scrolled.
    offset: i32 = 0,

    pub fn init(gpa: Allocator, facade: facades.AccessFacade) Gate {
        const found = facade.claim();
        return .{
            .facade = facade,
            .busy = found == .in_use,
            .offline = found == .offline,
            .forms = .init(gpa),
            .lists = .{ .arena = .init(gpa) },
            .membership = .init(gpa),
        };
    }

    /// Asks again whether the screens can go on; true when they can.
    pub fn reach(self: *Gate) bool {
        const found = self.facade.claim();
        self.busy = found == .in_use;
        self.offline = found == .offline;
        return found == .ready;
    }

    /// Nothing is sent while the database is another's or the server cannot be reached.
    pub fn stopped(self: *const Gate) bool {
        return self.busy or self.offline;
    }

    pub fn deinit(self: *Gate) void {
        if (self.signed()) self.facade.signOut();
        self.membership.deinit();
        self.lists.arena.deinit();
        self.forms.deinit();
    }

    /// The window is the shell's.
    pub fn opened(self: *const Gate) bool {
        return self.phase == .open;
    }

    /// There is a user: Escolher livro, or a ledger open.
    pub fn signed(self: *const Gate) bool {
        return self.phase == .choose or self.phase == .open;
    }

    /// The ledger and the first name of the user, as the menu shows them.
    pub fn brand(self: *const Gate, scratch: Allocator) ![]const u8 {
        const ledger = if (self.ledger) |*found| found.name.text() else "";
        return std.fmt.allocPrint(scratch, "Livro {s} · {s}", .{ ledger, access.firstName(self.name.text()) });
    }

    /// Back to Escolher livro, signed in still.
    pub fn choose(self: *Gate) void {
        self.phase = .choose;
        self.ledger = null;
        self.lists.stale = true;
        self.said = .{};
    }

    /// What was refused, on the `line` of its form. The end of the session on the server is of no form: the window goes
    /// back to Entrar, on the next pass.
    pub fn refuse(self: *Gate, here: Here, line: *lines.Line, refused: Refusal) !void {
        if (std.mem.eql(u8, refused.key, expired_key)) self.lists.expired = true else line.set(try here.said(refused));
    }

    /// Closes the session: Entrar again, with nothing of who left.
    pub fn signOut(self: *Gate, here: Here) void {
        self.leave();
        self.forms.empty();
        here.tell("Sessão de {s} encerrada", .{self.login.text()});
    }

    /// The session ended on the server: Entrar again, which says so.
    pub fn expire(self: *Gate, here: Here) !void {
        self.leave();
        self.said.set(try here.said(.rule(expired_key)));
    }

    fn leave(self: *Gate) void {
        self.facade.signOut();
        self.phase = .sign_in;
        self.admin = false;
        self.ledger = null;
        self.lists.stale = true;
        self.lists.expired = false;
        self.said = .{};
        self.offset = 0;
        self.forms.forget();
        self.forms.ledger.clear();
        self.membership.reset();
    }

    /// Reads the lists again, when something changed.
    pub fn refresh(self: *Gate) void {
        if (!self.lists.stale) return;
        const lists = &self.lists;
        lists.stale = false;
        lists.failed = false;
        _ = lists.arena.reset(.retain_capacity);
        const scratch = lists.arena.allocator();
        lists.ledgers = &.{};
        lists.invitations = &.{};
        lists.members = &.{};
        lists.pending = &.{};
        self.load(scratch) catch |err| {
            lists.failed = true;
            lists.expired = err == error.Expired;
        };
    }

    fn load(self: *Gate, scratch: Allocator) !void {
        const lists = &self.lists;
        if (self.ledger) |ledger| {
            lists.members = try self.facade.members(scratch, ledger.id);
            if (ledger.role == .owner) lists.pending = try self.facade.pending(scratch, ledger.id);
            return;
        }
        lists.ledgers = try self.facade.ledgers(scratch);
        lists.invitations = try self.facade.invitations(scratch);
    }

    /// Opens `ledger`: the shell shows it.
    pub fn open(self: *Gate, ledger: access.Ledger, here: Here) void {
        var chosen: Opened = .{ .id = ledger.id, .role = ledger.role };
        chosen.name.set(ledger.name);
        self.ledger = chosen;
        self.phase = .open;
        self.lists.stale = true;
        self.membership.reset();
        here.tell("Livro {s} aberto", .{ledger.name});
    }

    /// The window of the gate, until a ledger is open: Entrar or Criar usuário, or Escolher livro.
    pub fn build(self: *Gate, here: Here) !void {
        if (self.phase == .choose) {
            self.refresh();
            const choosing = @import("infrastructure/ui/screens/access/ledgers.zig");
            return choosing.build(self, here);
        }
        const forms = @import("infrastructure/ui/screens/access/entry.zig");
        try forms.build(self, here);
    }
};
