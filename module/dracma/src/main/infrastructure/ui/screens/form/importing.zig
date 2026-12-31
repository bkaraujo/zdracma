// imports: 19
//! Importação, in the steps Arquivo, Revisão and Importado: the file to read, chosen or typed as its
//! path, with the password of the PDF when it asks; then the review of the
//! document read, into the account most likely; and, once imported, how many lines were written. Nothing is written
//! before Importar.
const std = @import("std");

const confirm = @import("domain/importing.zig").confirm;
const documents = @import("domain/importing.zig").document;
const Document = documents.Document;
const reviews = @import("domain/importing.zig").review;
const Refusal = @import("domain/shared.zig").refusal.Refusal;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const messages = @import("domain/shared.zig").messages;
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const choosers = @import("infrastructure/ui/screens/dialog/file_pick.zig");
const reviewing = @import("infrastructure/ui/screens/form/importing_review.zig");
const Chosen = reviewing.Chosen;
const waits = @import("infrastructure/ui/screens/wait.zig");
const runners = @import("infrastructure/ui/shell/runner.zig");
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const Theme = themes.Theme;
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const buttons = @import("infrastructure/ui/widgets/button.zig");
const cards = @import("infrastructure/ui/widgets/card.zig");
const editors = @import("infrastructure/ui/widgets/editor.zig");
const lists = @import("infrastructure/ui/widgets/list.zig");
const texts = @import("infrastructure/ui/widgets/text.zig");

/// The document read and its file; the account chosen, when one fits.
const Read = struct { document: Document, file: []const u8, chosen: ?Chosen = null };

/// The lines written and where.
const Done = struct { count: usize, account: Id };

/// What reading a file needs, what is asked and what comes of it.
const Source = struct { io: std.Io };
const Request = struct { path: []const u8, password: []const u8 };
/// `unreadable`: the file could not be opened or read. `failed`: the reader ran into an error of its own.
const Loaded = union(enum) { unreadable, failed, refused: Refusal, done: Document };
/// The reading of a file as a question to the runner, answered by `readFile`.
const Reading = runners.Ask(Source, Request, Loaded, readFile);

/// The state of the screen; its step is what it holds: `done` is Importado, `read` is Revisão, neither is Arquivo.
pub const Importing = struct {
    /// What a document read holds, until the next one is read.
    arena: std.heap.ArenaAllocator,
    path: editors.Editor,
    password: editors.Editor,
    said: contexts.Note = .{},
    read: ?Read = null,
    accept: bool = false,
    done: ?Done = null,
    wait: waits.Wait = .{},
    /// The file being read, off the thread of the window where there is one.
    reading: Reading,
    /// What is on its way to be written.
    sent: Done = .{ .count = 0, .account = @splat(0) },
    scroll: lists.Scroll = .{},
    edits: reviewing.Edits,
    chooser: choosers.FilePick,
    /// The tab shown: Importar or Prefixos.
    tab: usize = 0,
    prefixes: @import("infrastructure/ui/screens/form/prefixes.zig").Prefixes,

    pub fn init(gpa: std.mem.Allocator) Importing {
        const edits: reviewing.Edits = .{ .category = .init(gpa) };
        return .{
            .arena = .init(gpa),
            .path = .init(gpa),
            .password = .init(gpa),
            .edits = edits,
            .chooser = .init(gpa),
            .reading = .init(gpa),
            .prefixes = .init(gpa),
        };
    }

    pub fn deinit(self: *Importing) void {
        self.arena.deinit();
        self.path.deinit();
        self.password.deinit();
        self.untype();
        self.edits.category.deinit();
        self.chooser.deinit();
        self.reading.deinit();
        self.prefixes.deinit();
    }

    /// The tabs Importar and Prefixos, and the one chosen under them.
    pub fn build(self: *Importing, ui: *Ui, theme: *const Theme, context: *Context) !void {
        const tab_bars = @import("infrastructure/ui/widgets/tabs.zig");
        const tabs = [_][]const u8{ messages.text("importing.ui.tab.import"), messages.text("importing.ui.tab.prefixes") };
        _ = try tab_bars.tabs(ui, theme, .{ .name = "tabs" }, &tabs, &self.tab);
        if (self.tab == 1) return self.prefixes.build(ui, theme, context);
        return self.steppedBuild(ui, theme, context);
    }

    /// The import, in its three steps.
    fn steppedBuild(self: *Importing, ui: *Ui, theme: *const Theme, context: *Context) !void {
        _ = try ui.open(.{ .name = "screen" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = ui.px(theme.space.medium) });
        if (self.wait.take(context)) |answer| {
            if (answer.refusal) |found| try self.refuse(context, .{ .refusal = found, .index = null }) else self.written();
        }
        try self.arrived(context);
        const at: usize = if (self.done != null) 2 else if (self.read != null) 1 else 0;
        try steps(ui, theme, at);
        if (self.done) |done| {
            try self.finished(ui, theme, context, done);
        } else if (self.read) |*found| {
            const shown: reviewing.Shown = .{
                .document = found.document,
                .file = found.file,
                .chosen = found.chosen,
                .accept = &self.accept,
                .edits = &self.edits,
            };
            try self.act(context, found, try reviewing.build(ui, theme, context, shown, &self.scroll));
        } else if (try self.pick(ui, theme, context)) try self.load(context);
        try ui.close();
    }

    pub fn overlays(self: *Importing, ui: *Ui, theme: *const Theme, context: *Context) !void {
        if (self.tab == 1) return self.prefixes.overlays(ui, theme, context);
        if (self.read) |found| if (found.chosen) |chosen| try reviewing.popup(ui, theme, context, chosen, &self.edits);
        const path = try self.chooser.build(ui, theme, context.book.io, context.scratch) orelse return;
        try self.path.set(path);
        self.said = .{};
    }

    /// The path of the file, typed or chosen, and the password of the PDF; true when Ler arquivo was pressed or a field
    /// submitted.
    fn pick(self: *Importing, ui: *Ui, theme: *const Theme, context: *const Context) !bool {
        try cards.begin(ui, theme, .{ .name = "file" }, .{ .width = .{ .grow = 1 } });
        try texts.label(ui, theme, .{ .name = "title" }, messages.text("importing.ui.file"), .{ .kind = .strong });
        const accepted = messages.text("importing.ui.accepted.short");
        try texts.label(ui, theme, .{ .name = "accepted" }, accepted, .{ .kind = .caption, .width = .{ .grow = 1 } });
        try texts.label(ui, theme, .{ .name = "path_label" }, messages.text("importing.ui.path"), .{ .kind = .tag });

        const fields = @import("infrastructure/ui/widgets/field.zig");
        const options: fields.Options = .{ .placeholder = messages.text("importing.ui.path.example"), .width = .{ .grow = 1 } };
        _ = try ui.open(.{ .name = "chosen" }, .{ .axis = .row, .width = .{ .grow = 1 }, .cross = .center, .gap = ui.px(theme.space.medium) });
        const typed = try fields.field(ui, theme, .{ .name = "path" }, &self.path, options);
        const choose_file = messages.text("importing.ui.choose_file");
        if (try buttons.button(ui, theme, .{ .name = "choose" }, choose_file, .{})) {
            const start = if (context.downloads) |found| found.path else ".";
            try self.chooser.show(context.book.io, start);
        }
        try ui.close();
        try texts.label(ui, theme, .{ .name = "password_label" }, messages.text("importing.ui.password"), .{ .kind = .tag });
        const secret: fields.Options = .{ .secret = true, .width = .{ .fixed = ui.px(320) } };
        const unlocked = try fields.field(ui, theme, .{ .name = "password" }, &self.password, secret);

        const dialogs = @import("infrastructure/ui/widgets/dialog.zig");
        try dialogs.said(ui, theme, self.said.shown(ui.input.edits));
        const pressed = try buttons.button(ui, theme, .{ .name = "read" }, messages.text("importing.ui.read"), .{ .kind = .primary });
        try cards.end(ui);
        return pressed or typed.submitted or unlocked.submitted;
    }

    /// Asks for the file of the path to be read; the password goes once to the reader, which wipes it, and leaves the
    /// field.
    fn load(self: *Importing, context: *Context) !void {
        if (self.reading.waiting) return;
        self.forget();
        const request: Request = .{ .path = self.path.slice(), .password = self.password.slice() };
        try self.reading.ask(context.book.local orelse context.book.runner, .{ .io = context.book.io }, request);
        std.crypto.secureZero(u8, self.password.text.items);
        try self.password.set("");
        try self.arrived(context);
    }

    /// Takes the file read, when it landed.
    fn arrived(self: *Importing, context: *Context) !void {
        const answer = self.reading.take() orelse return;
        defer self.reading.drop();
        _ = self.arena.reset(.retain_capacity);
        const a = self.arena.allocator();

        const copies = @import("infrastructure/ui/shell/copy.zig");
        switch (answer.result) {
            .unreadable => self.said.set(messages.text("importing.ui.unreadable")),
            .failed => return error.OutOfMemory,
            .refused => |refused| self.said.set(try context.refusal(try copies.deep(a, refused))),
            .done => |document| {
                const path = try a.dupe(u8, answer.args.path);
                var found: Read = .{ .document = try copies.deep(a, document), .file = std.fs.path.basename(path) };
                try self.guess(context, &found);
                self.read = found;
            },
        }
    }

    /// The account the document most likely goes into, when one fits.
    fn guess(self: *Importing, context: *Context, found: *Read) !void {
        switch (try reviews.likely(context.book.ledger(), self.arena.allocator(), found.document)) {
            .refused => {},
            .done => |id| try self.choose(context, found, id),
        }
    }

    fn choose(self: *Importing, context: *Context, found: *Read, account: Id) !void {
        const a = self.arena.allocator();
        const review = try self.reviewed(context, found.document, account);
        const choices = try a.alloc(reviewing.Choice, review.lines.len);
        for (choices, review.lines) |*choice, line| choice.* = .{ .include = line.status == .new, .category = line.category };
        found.chosen = .{ .account = account, .review = review, .choices = choices };
        try self.typeAhead(review);
    }

    /// A field of description for each line, with that of its prefix or the one suggested.
    fn typeAhead(self: *Importing, review: reviews.Review) !void {
        self.untype();
        const gpa = self.path.gpa;
        const typed = try gpa.alloc(editors.Editor, review.lines.len);
        for (typed) |*editor| editor.* = .init(gpa);
        self.edits.descriptions = typed;
        for (typed, review.lines) |*editor, line| {
            if (line.described()) |text| try editor.set(text);
        }
    }

    fn untype(self: *Importing) void {
        for (self.edits.descriptions) |*editor| editor.deinit();
        self.path.gpa.free(self.edits.descriptions);
        self.edits.descriptions = &.{};
        self.edits.category.open = false;
    }

    // coverage: off
    /// The review of the lines into `account`. A refusal, said with no lines, the screen doesn't let happen: the
    /// accounts offered are those the document fits.
    fn reviewed(self: *Importing, context: *Context, document: Document, account: Id) !reviews.Review {
        switch (try reviews.review(context.book.ledger(), self.arena.allocator(), document, account)) {
            .done => |value| return value,
            .refused => |refused| {
                self.said.set(try context.refusal(refused));
                context.warn(self.said.text());
                return .{ .account = account, .lines = &.{} };
            },
        }
    }

    fn act(self: *Importing, context: *Context, found: *Read, pressed: reviewing.Pressed) !void {
        switch (pressed) {
            .none => {},
            .change => self.forget(),
            .account => |id| try self.choose(context, found, id),
            .import => |chosen| try self.write(context, found.document, chosen),
        }
    }

    /// Back to the file; what was read stays in the arena until the next file.
    pub fn forget(self: *Importing) void {
        self.read = null;
        self.accept = false;
        self.said = .{};
        self.edits.category.open = false;
        self.scroll = .{};
    }

    /// Writes the lines chosen, all or none.
    fn write(self: *Importing, context: *Context, document: Document, chosen: Chosen) !void {
        const pending = @import("domain/importing.zig").confirm.pending;
        var entries: std.ArrayList(pending.Entry) = .empty;
        for (chosen.review.lines, chosen.choices, 0..) |line, choice, index| {
            if (line.status != .new or !choice.include) continue;
            try entries.append(context.scratch, .{
                .index = @intCast(index),
                .category = choice.category,
                .description = self.edits.descriptions[index].slice(),
            });
        }
        const source: ids.Source = .{ .random = context.book.io };
        const spec: confirm.Spec = .{
            .document = document,
            .account = chosen.account,
            .entries = entries.items,
            .accept_difference = self.accept,
            .source = source,
        };

        const actions = @import("infrastructure/ui/shell/actions.zig");
        if (try actions.importLines(context.book, context.scratch, spec)) |refused| return self.refuse(context, refused);
        self.sent = .{ .count = entries.items.len, .account = chosen.account };
        if (self.wait.hold(context, null)) return;
        self.written();
    }

    fn written(self: *Importing) void {
        self.forget();
        self.done = self.sent;
    }

    /// "Linha 3: …" when a line was refused; the refusal alone when the whole was. The review has no line of its own:
    /// it shows as a notice.
    fn refuse(self: *Importing, context: *Context, refused: confirm.LineRefusal) !void {
        const message = try context.refusal(refused.refusal);
        if (refused.index) |index| {
            self.said.set(try messages.fill(context.scratch, "importing.ui.line_refused", &.{
                .{ .name = "line", .value = .{ .plain = @intCast(index + 1) } },
                .{ .name = "message", .value = .{ .text = message } },
            }));
        } else self.said.set(message);
        context.warn(self.said.text());
    }

    fn finished(self: *Importing, ui: *Ui, theme: *const Theme, context: *Context, done: Done) !void {
        try cards.begin(ui, theme, .{ .name = "done" }, .{ .width = .{ .grow = 1 } });
        try texts.label(ui, theme, .{ .name = "title" }, messages.text("importing.ui.done"), .{ .kind = .strong });
        const text = try messages.fill(context.scratch, "importing.ui.written", &.{
            .{ .name = "account", .value = .{ .text = context.name(done.account) } },
            .{ .name = "count", .value = .{ .plain = @intCast(done.count) } },
        });
        try texts.label(ui, theme, .{ .name = "count" }, text, .{ .width = .{ .grow = 1 } });
        if (try buttons.button(ui, theme, .{ .name = "again" }, messages.text("importing.ui.again"), .{ .kind = .primary })) self.done = null;
        try cards.end(ui);
    }
};

/// Arquivo, Revisão and Importado, the one at `at` marked.
fn steps(ui: *Ui, theme: *const Theme, at: usize) !void {
    _ = try ui.open(.{ .name = "steps" }, .{ .axis = .row, .width = .{ .grow = 1 }, .gap = ui.px(theme.space.huge) });
    const names = [_][]const u8{ messages.text("importing.ui.file"), messages.text("importing.ui.review"), messages.text("importing.ui.done") };
    for (names, 1..) |name, number| {
        const text = try std.fmt.allocPrint(ui.scratch, "{d}. {s}", .{ number, name });
        try texts.label(ui, theme, .{ .index = number }, text, .{ .kind = if (number == at + 1) .strong else .muted });
    }
    try ui.close();
}

/// Reads the file of `request`: its bytes, up to one past the most the reader takes, and what they say.
fn readFile(source: Source, a: std.mem.Allocator, request: Request) Loaded {
    const password = @constCast(request.password);

    const reader = @import("infrastructure/importing/reader.zig");
    const limit: std.Io.Limit = .limited(reader.size_max + 1);
    const bytes = if (request.path.len == 0) "" else std.Io.Dir.cwd().readFileAlloc(source.io, request.path, a, limit) catch {
        std.crypto.secureZero(u8, password);
        return .unreadable;
    };
    const found = reader.read(a, bytes, password) catch return .failed;
    return switch (found) {
        .refused => |refused| .{ .refused = refused },
        .done => |document| .{ .done = document },
    };
}
