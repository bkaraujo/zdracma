//! Build tool: a squashfs 4.0 image (the file system of an AppImage, read by the type2 runtime's squashfuse and by the
//! kernel) from a tree of files, directories and symbolic links held in memory.
//! Each data block of `block_size` is deflated in zlib (the squashfs `gzip` compressor) when that makes it smaller, and
//! kept as it is otherwise. No fragments: a file's last block is only shorter. The metadata (inodes, directories, ids)
//! is not compressed: it is a few kilobytes. Everything belongs to root, and every time is `mtime`, so the image is
//! the same for the same files.
const std = @import("std");

/// Bytes of a file in each data block, before they are deflated; the last block of a file may have fewer.
pub const block_size: u32 = 128 * 1024;
/// The base 2 logarithm of `block_size`, which the superblock has too.
const block_log: u16 = 17;
/// Bytes of metadata (inodes, directories, ids) in each of its blocks; the last one of a table may have fewer.
const metadata_size = 8192;
/// The bit of a block's size that says it is stored as it is, not compressed.
const data_uncompressed: u32 = 1 << 24;
/// The bit of a metadata block's size that says it is stored as it is, not compressed.
const metadata_uncompressed: u16 = 0x8000;
/// The place of a table the image does not have.
const none: u64 = std.math.maxInt(u64);
/// Bytes of the `Superblock`, left empty at the start of the image and written when the tables are in place.
const superblock_size = 96;

/// An entry of the tree given to `image`; its name has no path.
pub const Node = struct {
    name: []const u8,
    kind: Kind,

    /// What the entry holds: the contents of a file, the target of a link or the entries of a directory.
    pub const Kind = union(enum) {
        file: File,
        link: []const u8,
        directory: []Node,
    };
    /// `executable` picks the permissions: 0755, or else 0644.
    pub const File = struct { data: []const u8, executable: bool };
};

/// The type of an inode, by its number in the format.
const Type = enum(u16) { directory = 1, file = 2, link = 3 };

/// The image of `root`, the children of the root directory, which are sorted by name in place.
pub fn image(arena: std.mem.Allocator, root: []Node, mtime: u32) ![]u8 {
    var writer: Writer = .{ .arena = arena, .mtime = mtime };
    try writer.data.appendNTimes(arena, 0, superblock_size);
    const count = total(root) + 1;
    const written = try writer.directory(root, 1, count + 1);

    const inode_table = writer.data.items.len;
    try writer.inodes.finish(arena);
    try writer.data.appendSlice(arena, writer.inodes.table.items);
    const directory_table = writer.data.items.len;
    try writer.directories.finish(arena);
    try writer.data.appendSlice(arena, writer.directories.table.items);
    // One id, root's: the table of ids is one block, found through an index of where its blocks start.
    const ids_block = writer.data.items.len;
    var ids: Metadata = .{};
    try ids.int(arena, u32, 0);
    try ids.finish(arena);
    try writer.data.appendSlice(arena, ids.table.items);
    const id_table = writer.data.items.len;
    try appendInt(&writer.data, arena, u64, ids_block);
    const used = writer.data.items.len;
    try writer.data.appendNTimes(arena, 0, std.mem.alignForward(usize, used, 4096) - used);

    const super: Superblock = .{
        .inodes = count,
        .mtime = mtime,
        .root = written.ref,
        .used = used,
        .id_table = id_table,
        .inode_table = inode_table,
        .directory_table = directory_table,
    };
    super.write(writer.data.items[0..superblock_size]);
    return writer.data.items;
}

/// The header of the image, in its first `superblock_size` bytes. The tables are offsets from the start of the image,
/// `root` is the reference of an inode (`Position.ref`) and `used` is the size without the padding at the end.
const Superblock = struct {
    inodes: u32,
    mtime: u32,
    root: u64,
    used: u64,
    id_table: u64,
    inode_table: u64,
    directory_table: u64,

    /// Flags: uncompressed inodes (0x1), uncompressed ids (0x800), no fragments (0x10), no extended attributes (0x200).
    const flags: u16 = 0x0001 | 0x0010 | 0x0200 | 0x0800;
    const gzip: u16 = 1;

    fn write(s: Superblock, out: []u8) void {
        var at: usize = 0;
        // Writes `value` in little endian at `offset`, and moves `offset` past it.
        const put = struct {
            fn put(bytes: []u8, offset: *usize, comptime T: type, value: T) void {
                std.mem.writeInt(T, bytes[offset.*..][0..@sizeOf(T)], value, .little);
                offset.* += @sizeOf(T);
            }
        }.put;
        put(out, &at, u32, 0x73717368);
        put(out, &at, u32, s.inodes);
        put(out, &at, u32, s.mtime);
        put(out, &at, u32, block_size);
        put(out, &at, u32, 0); // fragments
        put(out, &at, u16, gzip);
        put(out, &at, u16, block_log);
        put(out, &at, u16, flags);
        put(out, &at, u16, 1); // ids
        put(out, &at, u16, 4);
        put(out, &at, u16, 0);
        put(out, &at, u64, s.root);
        put(out, &at, u64, s.used);
        put(out, &at, u64, s.id_table);
        put(out, &at, u64, none); // extended attributes
        put(out, &at, u64, s.inode_table);
        put(out, &at, u64, s.directory_table);
        // With no fragments the table is never read: it is said to start where the ids do.
        put(out, &at, u64, s.id_table);
        put(out, &at, u64, none); // export table
        std.debug.assert(at == superblock_size);
    }
};

/// The inodes of `children` and of everything under them: each node takes one, and a directory its own after those of
/// what it holds, so a directory is always written after its children.
fn total(children: []const Node) u32 {
    var count: u32 = 0;
    for (children) |child| {
        count += 1;
        if (child.kind == .directory) count += total(child.kind.directory);
    }
    return count;
}

/// A table of metadata: blocks of up to `metadata_size` bytes, each after its two bytes of size.
const Metadata = struct {
    table: std.ArrayList(u8) = .empty,
    block: std.ArrayList(u8) = .empty,

    /// Where the next byte goes: the start of its block in the table, and its place in the block.
    fn position(m: *const Metadata) Position {
        return .{ .block = @intCast(m.table.items.len), .offset = @intCast(m.block.items.len) };
    }

    fn bytes(m: *Metadata, arena: std.mem.Allocator, data: []const u8) !void {
        var rest = data;
        while (rest.len > 0) {
            const room = metadata_size - m.block.items.len;
            const n = @min(room, rest.len);
            try m.block.appendSlice(arena, rest[0..n]);
            rest = rest[n..];
            if (m.block.items.len == metadata_size) try m.flush(arena);
        }
    }

    fn int(m: *Metadata, arena: std.mem.Allocator, comptime T: type, value: T) !void {
        var buffer: [@sizeOf(T)]u8 = undefined;
        std.mem.writeInt(T, &buffer, value, .little);
        try m.bytes(arena, &buffer);
    }

    fn flush(m: *Metadata, arena: std.mem.Allocator) !void {
        try appendInt(&m.table, arena, u16, @as(u16, @intCast(m.block.items.len)) | metadata_uncompressed);
        try m.table.appendSlice(arena, m.block.items);
        m.block.clearRetainingCapacity();
    }

    fn finish(m: *Metadata, arena: std.mem.Allocator) !void {
        if (m.block.items.len > 0) try m.flush(arena);
    }
};

/// A place in a table of metadata: `block` is where its block starts in the table, `offset` the byte inside the block.
const Position = struct {
    block: u32,
    offset: u16,

    fn ref(p: Position) u64 {
        return @as(u64, p.block) << 16 | p.offset;
    }
};

/// An inode written: its number, its reference (`Position.ref`) and its type.
const Written = struct { number: u32, at: Position, type: Type, ref: u64 };

/// Builds the image: the data blocks go straight into `data`, while the inodes and the directories grow in tables of
/// their own, put after them by `image`.
const Writer = struct {
    arena: std.mem.Allocator,
    mtime: u32,
    /// The whole image: the superblock's room, then the data blocks; the tables are appended at the end.
    data: std.ArrayList(u8) = .empty,
    inodes: Metadata = .{},
    directories: Metadata = .{},

    /// Writes the inodes of `children` with the numbers from `first` on, then the directory itself (number `first`
    /// plus their count) with `parent` as its parent.
    fn directory(w: *Writer, children: []Node, first: u32, parent: u32) !Written {
        std.mem.sort(Node, children, {}, struct {
            fn less(_: void, a: Node, b: Node) bool {
                return std.mem.lessThan(u8, a.name, b.name);
            }
        }.less);
        const own = first + total(children);
        const entries = try w.arena.alloc(Written, children.len);
        var next = first;
        var subdirectories: u32 = 0;
        for (children, entries) |*child, *entry| {
            switch (child.kind) {
                .directory => |grandchildren| {
                    entry.* = try w.directory(grandchildren, next, own);
                    next += total(grandchildren) + 1;
                    subdirectories += 1;
                },
                .file => |contents| {
                    entry.* = try w.file(contents, next);
                    next += 1;
                },
                .link => |target| {
                    entry.* = try w.link(target, next);
                    next += 1;
                },
            }
        }
        const listing = w.directories.position();
        const size = try w.list(children, entries);
        const at = w.inodes.position();
        try w.header(.directory, 0o755, own);
        try w.inodes.int(w.arena, u32, listing.block);
        try w.inodes.int(w.arena, u32, 2 + subdirectories);
        // The size counts the `.` and `..` no listing holds.
        try w.inodes.int(w.arena, u16, @intCast(size + 3));
        try w.inodes.int(w.arena, u16, listing.offset);
        try w.inodes.int(w.arena, u32, parent);
        return .{ .number = own, .at = at, .type = .directory, .ref = at.ref() };
    }

    /// The entries of a directory, in runs that share a block of inodes and a base inode number; returns its size.
    fn list(w: *Writer, children: []const Node, entries: []const Written) !usize {
        var size: usize = 0;
        var start: usize = 0;
        while (start < entries.len) {
            const base = entries[start];
            var end = start + 1;
            while (end < entries.len and end - start < 256 and entries[end].at.block == base.at.block and
                entries[end].number - base.number <= std.math.maxInt(i16)) : (end += 1)
            {}
            try w.directories.int(w.arena, u32, @intCast(end - start - 1));
            try w.directories.int(w.arena, u32, base.at.block);
            try w.directories.int(w.arena, u32, base.number);
            size += 12;
            for (children[start..end], entries[start..end]) |child, entry| {
                try w.directories.int(w.arena, u16, entry.at.offset);
                try w.directories.int(w.arena, i16, @intCast(entry.number - base.number));
                try w.directories.int(w.arena, u16, @intFromEnum(entry.type));
                try w.directories.int(w.arena, u16, @intCast(child.name.len - 1));
                try w.directories.bytes(w.arena, child.name);
                size += 8 + child.name.len;
            }
            start = end;
        }
        return size;
    }

    fn file(w: *Writer, data: Node.File, number: u32) !Written {
        const start = w.data.items.len;
        var sizes: std.ArrayList(u32) = .empty;
        var rest = data.data;
        while (rest.len > 0) {
            const chunk = rest[0..@min(rest.len, block_size)];
            rest = rest[chunk.len..];
            const deflated = try deflate(w.arena, chunk);
            if (deflated.len < chunk.len) {
                try w.data.appendSlice(w.arena, deflated);
                try sizes.append(w.arena, @intCast(deflated.len));
            } else {
                try w.data.appendSlice(w.arena, chunk);
                try sizes.append(w.arena, @as(u32, @intCast(chunk.len)) | data_uncompressed);
            }
        }
        const at = w.inodes.position();
        try w.header(.file, if (data.executable) 0o755 else 0o644, number);
        try w.inodes.int(w.arena, u32, @intCast(start));
        try w.inodes.int(w.arena, u32, std.math.maxInt(u32)); // no fragment
        try w.inodes.int(w.arena, u32, 0);
        try w.inodes.int(w.arena, u32, @intCast(data.data.len));
        for (sizes.items) |size| try w.inodes.int(w.arena, u32, size);
        return .{ .number = number, .at = at, .type = .file, .ref = at.ref() };
    }

    fn link(w: *Writer, target: []const u8, number: u32) !Written {
        const at = w.inodes.position();
        try w.header(.link, 0o777, number);
        try w.inodes.int(w.arena, u32, 1);
        try w.inodes.int(w.arena, u32, @intCast(target.len));
        try w.inodes.bytes(w.arena, target);
        return .{ .number = number, .at = at, .type = .link, .ref = at.ref() };
    }

    /// What every inode starts with; uid and gid are the index of root in the table of ids.
    fn header(w: *Writer, kind: Type, mode: u16, number: u32) !void {
        try w.inodes.int(w.arena, u16, @intFromEnum(kind));
        try w.inodes.int(w.arena, u16, mode);
        try w.inodes.int(w.arena, u16, 0);
        try w.inodes.int(w.arena, u16, 0);
        try w.inodes.int(w.arena, u32, w.mtime);
        try w.inodes.int(w.arena, u32, number);
    }
};

fn appendInt(list: *std.ArrayList(u8), arena: std.mem.Allocator, comptime T: type, value: T) !void {
    var buffer: [@sizeOf(T)]u8 = undefined;
    std.mem.writeInt(T, &buffer, value, .little);
    try list.appendSlice(arena, &buffer);
}

/// `data` deflated in a zlib stream, as the squashfs `gzip` compressor stores a block.
fn deflate(arena: std.mem.Allocator, data: []const u8) ![]u8 {
    const flate = std.compress.flate;
    var out: std.Io.Writer.Allocating = try .initCapacity(arena, data.len + 64);
    const window = try arena.alloc(u8, flate.max_window_len);
    var compress: flate.Compress = try .init(&out.writer, window, .zlib, .default);
    try compress.writer.writeAll(data);
    try compress.finish();
    return out.written();
}

const testing = std.testing;

/// A reader of what `image` writes, enough for the tests: the path of every node with its contents.
const Reader = struct {
    bytes: []const u8,
    inode_table: u64,
    directory_table: u64,

    fn init(bytes: []const u8) Reader {
        return .{
            .bytes = bytes,
            .inode_table = std.mem.readInt(u64, bytes[64..72], .little),
            .directory_table = std.mem.readInt(u64, bytes[72..80], .little),
        };
    }

    /// The `size` bytes of the table at `table` from `ref`, through as many blocks as they span.
    fn metadata(r: Reader, arena: std.mem.Allocator, table: u64, block: u64, offset: usize, size: usize) ![]u8 {
        var out: std.ArrayList(u8) = .empty;
        var at = table + block;
        var skip = offset;
        while (out.items.len < size) {
            const header = std.mem.readInt(u16, r.bytes[at..][0..2], .little);
            try testing.expect(header & metadata_uncompressed != 0);
            const length = header & ~metadata_uncompressed;
            const content = r.bytes[at + 2 ..][0..length];
            const n = @min(content.len - skip, size - out.items.len);
            try out.appendSlice(arena, content[skip..][0..n]);
            skip = 0;
            at += 2 + length;
        }
        return out.items;
    }

    fn inode(r: Reader, arena: std.mem.Allocator, ref: u64, size: usize) ![]u8 {
        return r.metadata(arena, r.inode_table, ref >> 16, @intCast(ref & 0xffff), size);
    }

    /// Every node under the directory at `ref`, as `<path> <what>` lines into `out`.
    fn walk(r: Reader, arena: std.mem.Allocator, ref: u64, prefix: []const u8, out: *std.ArrayList(u8)) anyerror!void {
        const head = try r.inode(arena, ref, 32);
        try testing.expectEqual(@as(u16, 1), std.mem.readInt(u16, head[0..2], .little));
        const block = std.mem.readInt(u32, head[16..20], .little);
        const size = std.mem.readInt(u16, head[24..26], .little) - 3;
        const offset = std.mem.readInt(u16, head[26..28], .little);
        const listing = try r.metadata(arena, r.directory_table, block, offset, size);
        var at: usize = 0;
        while (at < listing.len) {
            const count = std.mem.readInt(u32, listing[at..][0..4], .little) + 1;
            const start = std.mem.readInt(u32, listing[at + 4 ..][0..4], .little);
            at += 12;
            for (0..count) |_| {
                const entry_offset = std.mem.readInt(u16, listing[at..][0..2], .little);
                const name_size = std.mem.readInt(u16, listing[at + 6 ..][0..2], .little) + 1;
                const name = listing[at + 8 ..][0..name_size];
                at += 8 + name_size;
                const path = try std.fmt.allocPrint(arena, "{s}/{s}", .{ prefix, name });
                try r.node(arena, @as(u64, start) << 16 | entry_offset, path, out);
            }
        }
    }

    fn node(r: Reader, arena: std.mem.Allocator, ref: u64, path: []const u8, out: *std.ArrayList(u8)) !void {
        const head = try r.inode(arena, ref, 32);
        const mode = std.mem.readInt(u16, head[2..4], .little);
        switch (std.mem.readInt(u16, head[0..2], .little)) {
            1 => {
                try out.print(arena, "{s}/ {o}\n", .{ path, mode });
                try r.walk(arena, ref, path, out);
            },
            2 => {
                const size = std.mem.readInt(u32, head[28..32], .little);
                const blocks = std.math.divCeil(u32, size, block_size) catch unreachable;
                const full = try r.inode(arena, ref, 32 + 4 * blocks);
                var position: u64 = std.mem.readInt(u32, full[16..20], .little);
                var content: std.ArrayList(u8) = .empty;
                for (0..blocks) |i| {
                    const word = std.mem.readInt(u32, full[32 + 4 * i ..][0..4], .little);
                    const length = word & ~data_uncompressed;
                    const stored = r.bytes[position..][0..length];
                    position += length;
                    if (word & data_uncompressed != 0) {
                        try content.appendSlice(arena, stored);
                        continue;
                    }
                    var input: std.Io.Reader = .fixed(stored);
                    var decompress: std.compress.flate.Decompress = .init(&input, .zlib, &.{});
                    var all: std.Io.Writer.Allocating = .init(arena);
                    _ = try decompress.reader.streamRemaining(&all.writer);
                    try content.appendSlice(arena, all.written());
                }
                try testing.expectEqual(size, content.items.len);
                try out.print(arena, "{s} {o} {d} {x}\n", .{ path, mode, size, std.hash.Crc32.hash(content.items) });
            },
            3 => {
                const length = std.mem.readInt(u32, (try r.inode(arena, ref, 24))[20..24], .little);
                const target = (try r.inode(arena, ref, 24 + length))[24..];
                try out.print(arena, "{s} -> {s}\n", .{ path, target });
            },
            else => return error.UnknownInode,
        }
    }
};

test "the image holds the tree as it was given, sorted" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    // A file of three blocks, the last short; its first two compress, the random last one does not.
    const big = try arena.alloc(u8, 2 * block_size + 1000);
    @memset(big[0 .. 2 * block_size], 'a');
    var random: std.Random.DefaultPrng = .init(7);
    random.random().bytes(big[2 * block_size ..]);
    var bin = [_]Node{
        .{ .name = "dracma", .kind = .{ .file = .{ .data = big, .executable = true } } },
        .{ .name = "application.yaml", .kind = .{ .file = .{ .data = "dracma:\n", .executable = false } } },
    };
    var empty = [_]Node{};
    var root = [_]Node{
        .{ .name = "usr", .kind = .{ .directory = &bin } },
        .{ .name = "AppRun", .kind = .{ .link = "usr/dracma" } },
        .{ .name = "empty", .kind = .{ .directory = &empty } },
        .{ .name = "nothing", .kind = .{ .file = .{ .data = "", .executable = false } } },
    };
    const bytes = try image(arena, &root, 0);
    try testing.expectEqual(@as(usize, 0), bytes.len % 4096);
    try testing.expectEqual(@as(u32, 0x73717368), std.mem.readInt(u32, bytes[0..4], .little));
    try testing.expectEqual(@as(u32, 7), std.mem.readInt(u32, bytes[4..8], .little));
    try testing.expect(std.mem.readInt(u64, bytes[40..48], .little) <= bytes.len);

    var listed: std.ArrayList(u8) = .empty;
    const reader: Reader = .init(bytes);
    try reader.walk(arena, std.mem.readInt(u64, bytes[32..40], .little), "", &listed);
    const expected = try std.fmt.allocPrint(arena,
        \\/AppRun -> usr/dracma
        \\/empty/ 755
        \\/nothing 644 0 0
        \\/usr/ 755
        \\/usr/application.yaml 644 8 {x}
        \\/usr/dracma 755 {d} {x}
        \\
    , .{ std.hash.Crc32.hash("dracma:\n"), big.len, std.hash.Crc32.hash(big) });
    try testing.expectEqualStrings(expected, listed.items);
}

test "a directory of many entries spans blocks of metadata and runs of entries" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    // 600 links of long names: more than 256 entries in a run, and more than one block of inodes and of listing.
    const children = try arena.alloc(Node, 600);
    for (children, 0..) |*child, i| {
        const name = try std.fmt.allocPrint(arena, "link-{d:0>4}-{s}", .{ i, "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" });
        child.* = .{ .name = name, .kind = .{ .link = name } };
    }
    var root = [_]Node{.{ .name = "many", .kind = .{ .directory = children } }};
    const bytes = try image(arena, &root, 1);
    var listed: std.ArrayList(u8) = .empty;
    const reader: Reader = .init(bytes);
    try reader.walk(arena, std.mem.readInt(u64, bytes[32..40], .little), "", &listed);
    var lines = std.mem.splitScalar(u8, listed.items, '\n');
    try testing.expectEqualStrings("/many/ 755", lines.next().?);
    for (0..600) |i| {
        const name = try std.fmt.allocPrint(arena, "link-{d:0>4}-{s}", .{ i, "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" });
        try testing.expectEqualStrings(try std.fmt.allocPrint(arena, "/many/{s} -> {s}", .{ name, name }), lines.next().?);
    }
}
