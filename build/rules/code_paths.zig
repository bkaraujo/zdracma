//! Build rule: the code paths of the features (`docs/features/*.md`, section `## Caminhos`) name code that exists. Each
//! step is written `` `<file>:<function>` ``, `<file>` being the name of a `.zig` or `.js` file, with as much of its
//! directory as it takes to tell it from the others (`form/statement.zig:build`). The interface of a subject
//! (`statement.zig`, beside the folder `statement/`) stands for the files of its folder too: one named as it is there is not
//! another file of that name. It fails when:
//! - no file of `path_root` has that name, or more than one does;
//! - neither the file nor those of its folder declare the function, or the step names none.
//! It does not tell whether a step calls the next. Any other text between backticks (a route, a port) is not looked at.
//! A project without `path_docs` is not looked at. There is no comment that allows an exception.
//! Run by `build.of_business.zig`.
const std = @import("std");

const conf = @import("build/tools/conf.zig");
const group = @import("build/tools/group.zig");

/// The title of the section that is read, up to the next one of its level.
const section = "## Caminhos";

/// `docs` is `path_docs`, empty when not set, and `roots` the lines of `path_root`; `io` is null until a file is looked at.
const State = struct { arena: std.mem.Allocator, io: ?std.Io = null, docs: []const u8, roots: []const []const u8 };

pub const Context = *State;

pub fn read(arena: std.mem.Allocator, settings: conf.Conf) !Context {
    const state = try arena.create(State);
    const docs = try settings.texts(arena, "path_docs");
    state.* = .{ .arena = arena, .docs = if (docs.len == 0) "" else docs[0], .roots = try settings.texts(arena, "path_root") };
    return state;
}

pub fn check(unit: *group.Unit, state: Context) !usize {
    state.io = unit.io;
    return 0;
}

pub fn finish(state: Context) !usize {
    if (state.docs.len == 0) return 0;
    const io = state.io orelse return 0;
    var files: std.ArrayList([]const u8) = .empty;
    for (state.roots) |root| try list(state.arena, io, root, &files);
    var docs: std.ArrayList([]const u8) = .empty;
    try list(state.arena, io, state.docs, &docs);

    var failures: usize = 0;
    for (docs.items) |doc| {
        if (!std.mem.endsWith(u8, doc, ".md")) continue;
        const text = try std.Io.Dir.cwd().readFileAlloc(io, doc, state.arena, .unlimited);
        for (try steps(state.arena, text)) |step| {
            const problem = try problemOf(state.arena, io, files.items, step) orelse continue;
            failures += 1;
            std.debug.print("{s}:{d}: error: '{s}:{s}': {s}\n", .{ doc, step.line, step.file, step.function, problem });
        }
    }
    return failures;
}

/// Adds to `files` the path of every file under `root`.
fn list(arena: std.mem.Allocator, io: std.Io, root: []const u8, files: *std.ArrayList([]const u8)) !void {
    const dir = try std.Io.Dir.cwd().openDir(io, root, .{ .iterate = true });
    defer dir.close(io);
    var walker = try dir.walk(arena);
    defer walker.deinit();
    while (try walker.next(io)) |item| {
        if (item.kind == .file) try files.append(arena, try std.fs.path.join(arena, &.{ root, item.path }));
    }
}

/// A step of a path: `function` is empty when the document names only the file.
const Step = struct { file: []const u8, function: []const u8, line: usize };

/// The steps of the section of `text`, in order.
fn steps(arena: std.mem.Allocator, text: []const u8) ![]const Step {
    var result: std.ArrayList(Step) = .empty;
    var inside = false;
    var number: usize = 0;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw| {
        number += 1;
        const line = std.mem.trimEnd(u8, raw, " \r");
        if (std.mem.startsWith(u8, line, "## ")) inside = std.mem.eql(u8, line, section);
        if (!inside) continue;
        // What is between backticks is every other part.
        var parts = std.mem.splitScalar(u8, line, '`');
        _ = parts.next();
        while (parts.next()) |code| : (_ = parts.next()) {
            const colon = std.mem.indexOfScalar(u8, code, ':') orelse code.len;
            const file = code[0..colon];
            if (!std.mem.endsWith(u8, file, ".zig") and !std.mem.endsWith(u8, file, ".js")) continue;
            try result.append(arena, .{ .file = file, .function = if (colon == code.len) "" else code[colon + 1 ..], .line = number });
        }
    }
    return result.items;
}

/// Why `step` leads nowhere, or null when it is in the code.
fn problemOf(arena: std.mem.Allocator, io: std.Io, files: []const []const u8, step: Step) !?[]const u8 {
    if (step.function.len == 0) return "names no function (`<file>:<function>`)";
    const path = switch (locate(files, step.file)) {
        .none => return "no such file in `path_root`",
        .many => return "more than one file has this name: write its directory too",
        .one => |path| path,
    };
    for (files) |file| {
        if (!std.mem.eql(u8, file, path) and !std.mem.eql(u8, std.fs.path.dirname(file) orelse "", folderOf(path))) continue;
        const text = try std.Io.Dir.cwd().readFileAllocOptions(io, file, arena, .unlimited, .of(u8), 0);
        if (try declares(arena, file, text, step.function)) return null;
    }
    return try std.fmt.allocPrint(arena, "{s} declares no such function", .{path});
}

const Located = union(enum) { none, many, one: []const u8 };

/// The folder of the subject `path` is the interface of, when there is one.
fn folderOf(path: []const u8) []const u8 {
    return path[0 .. path.len - std.fs.path.extension(path).len];
}

/// Whether `path` is the file of a folder named as the folder is, and its interface is among `files` and answers to `name`
/// too: `toast.zig` is the interface, `toast/toast.zig` the file.
fn within(files: []const []const u8, path: []const u8, name: []const u8) bool {
    const folder = std.fs.path.dirname(path) orelse return false;
    if (!std.mem.eql(u8, std.fs.path.stem(path), std.fs.path.basename(folder))) return false;
    for (files) |file| {
        if (std.mem.endsWith(u8, file, name) and std.mem.eql(u8, folderOf(file), folder)) return true;
    }
    return false;
}

/// The file of `files` whose path ends in the whole names of `name`. Of an interface and the file of its folder with its
/// name, it is the interface.
fn locate(files: []const []const u8, name: []const u8) Located {
    var result: Located = .none;
    for (files) |path| {
        if (!std.mem.endsWith(u8, path, name)) continue;
        if (path.len > name.len and path[path.len - name.len - 1] != '/') continue;
        if (within(files, path, name)) continue;
        if (result != .none) return .many;
        result = .{ .one = path };
    }
    return result;
}

/// Whether `text`, of the file `path`, declares `function`: a `fn` in Zig; in JavaScript, a `const` or a `function`.
fn declares(arena: std.mem.Allocator, path: []const u8, text: [:0]const u8, function: []const u8) !bool {
    if (std.mem.endsWith(u8, path, ".zig")) {
        const source = @import("build/tools/source.zig");
        for ((try source.parse(arena, text)).functions) |found| {
            if (std.mem.eql(u8, found.name, function)) return true;
        }
        return false;
    }
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        var words = std.mem.tokenizeAny(u8, line, " \t(");
        var word = words.next() orelse continue;
        if (std.mem.eql(u8, word, "async")) word = words.next() orelse continue;
        if (!std.mem.eql(u8, word, "const") and !std.mem.eql(u8, word, "function")) continue;
        if (std.mem.eql(u8, words.next() orelse continue, function)) return true;
    }
    return false;
}

test "reads the steps of the section and nothing else" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const found = try steps(arena.allocator(),
        \\`out.zig:before`
        \\## Caminhos
        \\- **Salvar:** `a.js:save` → `PUT /x/{id}` → `ui/b.zig:edit`, `Port`
        \\- `c.zig`
        \\## Código
        \\- `out.zig:after`
    );
    try std.testing.expectEqual(3, found.len);
    try std.testing.expectEqualStrings("a.js", found[0].file);
    try std.testing.expectEqualStrings("save", found[0].function);
    try std.testing.expectEqual(3, found[0].line);
    try std.testing.expectEqualStrings("ui/b.zig", found[1].file);
    try std.testing.expectEqualStrings("", found[2].function);
}

test "finds a file by the end of its path, when only one has it" {
    const files = [_][]const u8{ "m/ledger/statement.zig", "m/form/statement.zig", "m/restatement.zig" };
    try std.testing.expectEqual(Located.many, locate(&files, "statement.zig"));
    try std.testing.expectEqualStrings(files[1], locate(&files, "form/statement.zig").one);
    try std.testing.expectEqual(Located.none, locate(&files, "ment.zig"));
}

test "the interface of a folder stands for the file in it of the same name" {
    const files = [_][]const u8{ "m/toast.zig", "m/toast/toast.zig", "m/toast/types.zig", "m/main/main.zig" };
    try std.testing.expectEqualStrings(files[0], locate(&files, "toast.zig").one);
    try std.testing.expectEqualStrings(files[1], locate(&files, "toast/toast.zig").one);
    try std.testing.expectEqualStrings(files[3], locate(&files, "main.zig").one);
    try std.testing.expectEqualStrings("m/toast", folderOf(files[0]));
}

test "finds a function by its declaration, not by its calls" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const zig = "const S = struct { fn kept() void {} }; fn f() void { S.kept(); gone(); }";
    try std.testing.expect(try declares(a, "a.zig", zig, "kept"));
    try std.testing.expect(!try declares(a, "a.zig", zig, "gone"));
    const js = "    const save = () => gone();\n    async function load() {}\n";
    try std.testing.expect(try declares(a, "a.js", js, "save"));
    try std.testing.expect(try declares(a, "a.js", js, "load"));
    try std.testing.expect(!try declares(a, "a.js", js, "gone"));
}
