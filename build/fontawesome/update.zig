//! Writes the icons of `commons/icons.zig` from the npm package of Font Awesome Free, run from the root as
//! `zig run build/fontawesome/update.zig -- <package directory> module/commons/src/main/icons/catalog`, where the package
//! directory is the `package/` of `@fortawesome/fontawesome-free-<version>.tgz`, untarred.
//! Each `<style>.txt` has a `<name> <path data>` line per SVG of `svgs-full/<style>`, sorted by name, but for the SVGs
//! of the aliases, copies of the icon's; `aliases.txt`, a `<alias> <name>` line per alias of
//! `metadata/icon-families.json`, sorted; `LICENSE.txt` is the package's.
//! After it, update `version` in `icons/catalog/types.zig` and the counts of its tests.
const std = @import("std");

/// The styles of the free package: the directories of `svgs-full`, and the names of the files written.
const styles = [_][]const u8{ "solid", "regular", "brands" };

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const io = init.io;
    const args = try init.minimal.args.toSlice(arena);
    if (args.len != 3) std.process.fatal("usage: {s} <package directory> <output directory>", .{args[0]});

    const package = try std.Io.Dir.cwd().openDir(io, args[1], .{});
    defer package.close(io);
    const out = try std.Io.Dir.cwd().createDirPathOpen(io, args[2], .{});
    defer out.close(io);

    var aliases: Aliases = .empty;
    try out.writeFile(io, .{ .sub_path = "aliases.txt", .data = try aliasLines(arena, io, package, &aliases) });
    for (styles) |style| {
        const lines = try styleLines(arena, io, package, style, aliases);
        try out.writeFile(io, .{ .sub_path = try std.fmt.allocPrint(arena, "{s}.txt", .{style}), .data = lines });
    }
    const license = try package.readFileAlloc(io, "LICENSE.txt", arena, .unlimited);
    try out.writeFile(io, .{ .sub_path = "LICENSE.txt", .data = license });
}

/// The names of the aliases, whose SVGs are left out for being copies of the icon's.
const Aliases = std.StringHashMapUnmanaged(void);

fn styleLines(arena: std.mem.Allocator, io: std.Io, package: std.Io.Dir, style: []const u8, aliases: Aliases) ![]const u8 {
    const dir = try package.openDir(io, try std.fmt.allocPrint(arena, "svgs-full/{s}", .{style}), .{ .iterate = true });
    defer dir.close(io);
    var lines: std.ArrayList([]const u8) = .empty;
    var iterator = dir.iterate();
    while (try iterator.next(io)) |entry| {
        if (!std.mem.endsWith(u8, entry.name, ".svg")) continue;
        const svg = try dir.readFileAlloc(io, entry.name, arena, .unlimited);
        const name = entry.name[0 .. entry.name.len - ".svg".len];
        if (aliases.contains(name)) continue;
        try lines.append(arena, try std.fmt.allocPrint(arena, "{s} {s}\n", .{ name, try pathData(svg, entry.name) }));
    }
    return sorted(arena, lines.items);
}

/// The `d` of the one `<path>` of `svg`, in the square `0 0 640 640`.
fn pathData(svg: []const u8, name: []const u8) ![]const u8 {
    if (std.mem.indexOf(u8, svg, "viewBox=\"0 0 640 640\"") == null) std.process.fatal("{s}: not a 640 square", .{name});
    if (std.mem.count(u8, svg, "<path") != 1) std.process.fatal("{s}: not one path", .{name});
    const start = (std.mem.indexOf(u8, svg, " d=\"") orelse std.process.fatal("{s}: no path data", .{name})) + 4;
    const end = std.mem.indexOfScalarPos(u8, svg, start, '"') orelse std.process.fatal("{s}: unclosed path data", .{name});
    return svg[start..end];
}

fn aliasLines(arena: std.mem.Allocator, io: std.Io, package: std.Io.Dir, aliases: *Aliases) ![]const u8 {
    const text = try package.readFileAlloc(io, "metadata/icon-families.json", arena, .unlimited);
    const root = try std.json.parseFromSliceLeaky(std.json.Value, arena, text, .{});
    var lines: std.ArrayList([]const u8) = .empty;
    var icons = root.object.iterator();
    while (icons.next()) |icon| {
        const listed = icon.value_ptr.object.get("aliases") orelse continue;
        const names = listed.object.get("names") orelse continue;
        for (names.array.items) |alias| {
            try aliases.put(arena, alias.string, {});
            try lines.append(arena, try std.fmt.allocPrint(arena, "{s} {s}\n", .{ alias.string, icon.key_ptr.* }));
        }
    }
    return sorted(arena, lines.items);
}

fn sorted(arena: std.mem.Allocator, lines: [][]const u8) ![]const u8 {
    std.mem.sort([]const u8, lines, {}, struct {
        fn less(_: void, a: []const u8, b: []const u8) bool {
            return std.mem.order(u8, key(a), key(b)) == .lt;
        }
        fn key(line: []const u8) []const u8 {
            return line[0 .. std.mem.indexOfScalar(u8, line, ' ') orelse line.len];
        }
    }.less);
    return std.mem.concat(arena, u8, lines);
}
