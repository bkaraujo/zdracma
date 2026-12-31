// imports: 17
//! The gate of the standalone mode, after the prototype: before the menu, the window shows Entrar (or Criar usuário),
//! then Escolher livro; once a ledger is chosen, the shell opens on it. The user of the session and the ledger open
//! are kept here, and so are the lists of the screens of access, read again only when something changed.
const std = @import("std");
const Allocator = std.mem.Allocator;

const facades = @import("application/ports/access_facade.zig");
const i18n = @import("commons/i18n.zig");
const access = @import("domain/access/access.zig");
const Id = @import("domain/shared.zig").id.Id;
const Refusal = @import("domain/shared.zig").refusal.Refusal;
const messages = @import("domain/shared.zig").messages;
const members = @import("infrastructure/ui/screens/access/members.zig");
const requests = @import("infrastructure/ui/screens/access/requests.zig");
const runners = @import("infrastructure/ui/shell/runner.zig");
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

    /// The message of `key`, filled by `args`, as a notice of what was done.
    pub fn told(self: Here, comptime key: []const u8, args: []const i18n.Arg) !void {
        self.toasts.push(try messages.fill(self.scratch, key, args), self.now);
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

/// The state of the gate, kept while the window is open: who is signed in, the ledger open (null until one is) and
/// what the screens of access keep. `deinit` closes a session still open.
pub const Gate = struct {
    facade: facades.AccessFacade,
    /// Where the facade is asked; none, and it is asked at once.
    runner: ?*runners.Runner = null,
    /// Where the lists are read, over a connection that only reads; none, and they are read as the rest is asked.
    reads: ?*runners.Runner = null,
    reader: ?facades.AccessFacade = null,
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

    pub fn init(gpa: Allocator, facade: facades.AccessFacade) Gate {
        var gate = unasked(gpa, facade);
        _ = gate.reached(facade.claim());
        return gate;
    }

    /// `init` that asks nothing of the facade: `probe` does, once the gate is where it stays, so that the window opens
    /// without waiting for the server.
    pub fn unasked(gpa: Allocator, facade: facades.AccessFacade) Gate {
        return .{
            .facade = facade,
            .asking = .init(gpa),
            .reading = .init(gpa),
            .leaving = .init(gpa),
            .forms = .init(gpa),
            .lists = .{ .arena = .init(gpa) },
            .membership = .init(gpa),
        };
    }

    /// Asks whether the screens can go on; nothing is said when they can.
    pub fn probe(self: *Gate) !void {
        try self.asking.ask(self.runner, self.facade, .{ .request = .{ .reach = .{ .notice = "" } } });
    }

    /// Whether the screens can go on, as the facade last said.
    fn reached(self: *Gate, found: facades.Reach) bool {
        self.busy = found == .in_use;
        self.offline = found == .offline;
        return found == .ready;
    }

    /// Asks the facade for `request`, and acts on the answer: at once, or when it lands. One at a time: another asked
    /// for meanwhile is refused with a notice.
    pub fn ask(self: *Gate, here: Here, request: requests.Request) !void {
        if (self.asking.waiting) return here.toasts.push(try here.said(.rule("ledger.write.busy")), here.now);
        try self.asking.ask(self.runner, self.facade, .{ .request = request });
        try self.settle(here);
    }

    /// Acts on the answer that landed, if one did.
    // unwraps: 1
    pub fn settle(self: *Gate, here: Here) anyerror!void {
        const answer = self.asking.take() orelse return;
        const entry = @import("infrastructure/ui/screens/access/entry.zig");
        const ledgers = @import("infrastructure/ui/screens/access/ledgers.zig");
        const confirm = @import("infrastructure/ui/screens/access/confirm.zig");
        switch (answer.args.request) {
            .reach => |sent| if (self.reached(answer.result.reach) and sent.notice.len > 0) here.tell("{s}", .{sent.notice}),
            .sign_in => try entry.signed(self, here, answer.result.signed),
            .create_user => |user| try entry.created(self, here, user.login, user.name, answer.result.written),
            .import_legacy => if (answer.result.imported) try here.told("access.ui.ledger.imported", &.{
                .{ .name = "name", .value = .{ .text = access.legacy_ledger } },
            }),
            // Asked by `leaving`, whose answer is not taken; the reload, by the app.
            .sign_out, .reload => unreachable,
            .answer => |sent| try ledgers.answered(self, here, sent.ledger, sent.accept, answer.result.written),
            .create_ledger => |sent| try ledgers.created(self, here, sent.name, answer.result.written),
            .rename => |sent| try members.renamed(self, here, sent.ledger, sent.name, answer.result.written),
            .invite => |sent| try members.invited(self, here, sent.login, answer.result.written),
            .revoke => |sent| try members.revoked(self, here, sent.login, answer.result.written),
            .remove_member => try confirm.removed(self, here, answer.result.written),
            .leave_ledger => try confirm.left(self, here, answer.result.written),
            .remove_ledger => try confirm.deleted(self, here, answer.result.written),
        }
    }

    /// Nothing is sent while the database is another's or the server cannot be reached.
    pub fn stopped(self: *const Gate) bool {
        return self.busy or self.offline;
    }

    pub fn deinit(self: *Gate) void {
        if (self.signed()) self.facade.signOut();
        self.asking.deinit();
        self.reading.deinit();
        self.leaving.deinit();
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
        return messages.fill(scratch, "access.ui.brand", &.{
            .{ .name = "ledger", .value = .{ .text = ledger } },
            .{ .name = "user", .value = .{ .text = access.firstName(self.name.text()) } },
        });
    }

    /// Back to Escolher livro, signed in still.
    pub fn choose(self: *Gate) void {
        self.phase = .choose;
        self.ledger = null;
        self.lists.ledgers = &.{};
        self.lists.invitations = &.{};
        self.lists.stale = true;
        self.said = .{};
    }

    /// What was refused, on the `line` of its form. The end of the session on the server is of no form: the window goes
    /// back to Entrar, on the next pass.
    pub fn refuse(self: *Gate, here: Here, line: *toasts.Note, refused: Refusal) !void {
        if (std.mem.eql(u8, refused.key, expired_key)) self.lists.expired = true else line.set(try here.said(refused));
    }

    /// Closes the session: Entrar again, with nothing of who left.
    pub fn signOut(self: *Gate, here: Here) !void {
        try self.leave();
        self.forms.empty();
        try here.told("access.ui.signed_out", &.{.{ .name = "login", .value = .{ .text = self.login.text() } }});
    }

    /// The session ended on the server: Entrar again, which says so.
    pub fn expire(self: *Gate, here: Here) !void {
        try self.leave();
        self.said.set(try here.said(.rule(expired_key)));
    }

    fn leave(self: *Gate) !void {
        self.asking.drop();
        self.reading.drop();
        self.leaving.drop();
        try self.leaving.ask(self.runner, self.facade, .{ .request = .sign_out });
        self.phase = .sign_in;
        self.admin = false;
        self.ledger = null;
        self.lists.stale = true;
        self.lists.expired = false;
        self.lists.asked = false;
        self.said = .{};
        self.offset = 0;
        self.forms.forget();
        self.forms.ledger.clear();
        self.membership.reset();
    }

    /// The lists are read again (F5), by the screen that shows them; Escolher livro then says so.
    pub fn reload(self: *Gate) void {
        self.lists.stale = true;
        self.lists.asked = self.phase == .choose;
    }

    /// Reads the lists again, when something changed. Those read before stay until the new ones land.
    pub fn refresh(self: *Gate) !void {
        const lists = &self.lists;
        if (lists.stale) {
            lists.stale = false;
            self.reading.drop();
            const wanted: requests.Wanted = .{ .ledger = if (self.ledger) |ledger| .{ .id = ledger.id, .owner = ledger.role == .owner } else null };
            try self.reading.ask(self.reads orelse self.runner, self.reader orelse self.facade, wanted);
        }
        const answer = self.reading.take() orelse return;
        _ = lists.arena.reset(.retain_capacity);
        lists.failed = false;
        const found = answer.result catch |err| blk: {
            lists.failed = true;
            lists.expired = err == error.Expired;
            break :blk requests.Lists{};
        };
        const copies = @import("infrastructure/ui/shell/copy.zig");
        const kept = try copies.deep(lists.arena.allocator(), found);
        lists.ledgers = kept.ledgers;
        lists.invitations = kept.invitations;
        lists.members = kept.members;
        lists.pending = kept.pending;
    }

    /// Opens `ledger`: the shell shows it.
    pub fn open(self: *Gate, ledger: access.Ledger, here: Here) !void {
        var chosen: Opened = .{ .id = ledger.id, .role = ledger.role };
        chosen.name.set(ledger.name);
        self.ledger = chosen;
        self.phase = .open;
        self.lists.members = &.{};
        self.lists.pending = &.{};
        self.lists.stale = true;
        self.lists.asked = false;
        self.membership.reset();
        // Read on the runner, the ledger is told as open when it is.
        if (self.runner != null) return;
        try here.told("access.ui.ledger.opened", &.{.{ .name = "name", .value = .{ .text = ledger.name } }});
    }

    /// The window of the gate, until a ledger is open: Entrar or Criar usuário, or Escolher livro.
    pub fn build(self: *Gate, here: Here) !void {
        try self.settle(here);
        // A ledger chosen that is still being read keeps Escolher livro on the window.
        if (self.phase == .choose or self.phase == .open) {
            try self.refresh();
            if (self.lists.asked and !self.reading.waiting) {
                self.lists.asked = false;
                if (!self.lists.failed) try here.told("shell.reloaded", &.{});
            }
            const choosing = @import("infrastructure/ui/screens/access/ledgers.zig");
            return choosing.build(self, here);
        }
        const forms = @import("infrastructure/ui/screens/access/entry.zig");
        try forms.build(self, here);
    }
};
