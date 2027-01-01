//! The types of `screens/form/importing`. The functions are in the other files of the directory; a type names the ones
//! that are its methods.
const std = @import("std");

const documents = @import("domain/importing.zig").document;
const Document = documents.Document;
const Refusal = @import("domain/shared.zig").refusal.Refusal;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const contexts = @import("infrastructure/ui/screens/context.zig");
const choosers = @import("infrastructure/ui/screens/dialog/file_pick.zig");
const importing = @import("infrastructure/ui/screens/form/importing/importing.zig");
const reviewing = @import("infrastructure/ui/screens/form/importing_review.zig");
const Chosen = reviewing.Chosen;
const waits = @import("infrastructure/ui/screens/wait.zig");
const runners = @import("infrastructure/ui/shell.zig").runner;
const editors = @import("infrastructure/ui/widgets.zig").editor;
const lists = @import("infrastructure/ui/widgets.zig").list;

/// The document read and its file; the account chosen, when one fits.
pub const Read = struct { document: Document, file: []const u8, chosen: ?Chosen = null };

/// The lines written and where.
pub const Done = struct { count: usize, account: Id };

/// What reading a file needs, what is asked and what comes of it.
pub const Source = struct { io: std.Io };

pub const Request = struct { path: []const u8, password: []const u8 };

/// `unreadable`: the file could not be opened or read. `failed`: the reader ran into an error of its own.
pub const Loaded = union(enum) { unreadable, failed, refused: Refusal, done: Document };

/// The reading of a file as a question to the runner, answered by `readFile`.
const Reading = runners.Ask(Source, Request, Loaded, importing.readFile);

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

    pub const init = importing.init;
    pub const deinit = importing.deinit;
    pub const build = importing.build;
    pub const overlays = importing.overlays;
    pub const forget = importing.forget;
};
