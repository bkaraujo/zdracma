//! An OCI image of one layer, written as the archive `docker load` and `podman load` read (`zig build docker`): the
//! image layout 1.0 (`oci-layout`, `index.json`, `blobs/sha256/<digest>`) and, beside it, the `manifest.json` of
//! `docker save`, for the Docker engines that do not read the layout. The layer is a tar (ustar) without compression,
//! and the archive too; every entry belongs to root unless it says otherwise, and has the date 0, and the entries are
//! sorted by path, so the same entries give the same bytes and the same digests.
const std = @import("std");
const Allocator = std.mem.Allocator;

const squashfs = @import("build/tools/squashfs.zig");

/// One entry of a tar: its path without the leading `/` (`opt/dracma/dracma`), its permissions and owner.
pub const Entry = struct {
    path: []const u8,
    mode: u32 = 0o755,
    uid: u32 = 0,
    kind: Kind,

    /// What the entry is: `file` has its contents and `link` its target.
    pub const Kind = union(enum) { directory, file: []const u8, link: []const u8 };
};

/// What the image runs and how it is named.
pub const Image = struct {
    /// `<repository>:<tag>`, as `docker load` lists it (`dracma-server:latest`).
    name: []const u8,
    /// The CPU as OCI writes it: `amd64` or `arm64`.
    architecture: []const u8,
    entrypoint: []const []const u8,
    cmd: []const []const u8 = &.{},
    /// `KEY=value`.
    env: []const []const u8 = &.{},
    /// `uid:gid`; empty is root.
    user: []const u8 = "",
    workdir: []const u8 = "",
    /// TCP ports the image documents (`EXPOSE`).
    ports: []const u16 = &.{},
};

/// The OCI name of a CPU of Zig (`x86_64` → `amd64`, `aarch64` → `arm64`); null for one with no image.
pub fn architecture(cpu: []const u8) ?[]const u8 {
    if (std.mem.eql(u8, cpu, "x86_64")) return "amd64";
    if (std.mem.eql(u8, cpu, "aarch64")) return "arm64";
    return null;
}

/// The entries of `nodes` under `prefix` (a path without the leading `/`), and the directories of `prefix` itself:
/// directories and executables 0755, other files 0644, all of root.
pub fn fromNodes(arena: Allocator, list: *std.ArrayList(Entry), prefix: []const u8, nodes: []const squashfs.Node) !void {
    var parents = std.mem.splitScalar(u8, prefix, '/');
    var end: usize = 0;
    while (parents.next()) |part| {
        end += part.len;
        try list.append(arena, .{ .path = prefix[0..end], .kind = .directory });
        end += 1;
    }
    try under(arena, list, prefix, nodes);
}

fn under(arena: Allocator, list: *std.ArrayList(Entry), prefix: []const u8, nodes: []const squashfs.Node) !void {
    for (nodes) |node| {
        const path = try std.fmt.allocPrint(arena, "{s}/{s}", .{ prefix, node.name });
        switch (node.kind) {
            .directory => |children| {
                try list.append(arena, .{ .path = path, .kind = .directory });
                try under(arena, list, path, children);
            },
            .file => |file| try list.append(arena, .{ .path = path, .mode = if (file.executable) 0o755 else 0o644, .kind = .{ .file = file.data } }),
            .link => |target| try list.append(arena, .{ .path = path, .mode = 0o777, .kind = .{ .link = target } }),
        }
    }
}

/// The archive of `image` with `entries` as its only layer.
pub fn archive(arena: Allocator, image: Image, entries: []Entry) ![]u8 {
    const layer_bytes = try tar(arena, entries);
    const layer = try Blob.of(arena, layer_bytes);
    const config = try Blob.of(arena, try configJson(arena, image, layer.digest));
    const manifest = try Blob.of(arena, try manifestJson(arena, config, layer));
    const tag = if (std.mem.findScalarLast(u8, image.name, ':')) |colon| image.name[colon + 1 ..] else "latest";

    var outer: std.ArrayList(Entry) = .empty;
    try outer.appendSlice(arena, &.{
        .{ .path = "blobs", .kind = .directory },
        .{ .path = "blobs/sha256", .kind = .directory },
        .{ .path = "oci-layout", .mode = 0o644, .kind = .{ .file = "{\"imageLayoutVersion\":\"1.0.0\"}" } },
        .{ .path = "index.json", .mode = 0o644, .kind = .{ .file = try indexJson(arena, image, manifest, tag) } },
        .{ .path = "manifest.json", .mode = 0o644, .kind = .{ .file = try dockerManifest(arena, image, config, layer) } },
    });
    for ([_]Blob{ layer, config, manifest }) |blob| {
        try outer.append(arena, .{ .path = try blob.path(arena), .mode = 0o644, .kind = .{ .file = blob.bytes } });
    }
    return tar(arena, outer.items);
}

/// The bytes of a blob and their digest, `sha256:<hex>`.
const Blob = struct {
    bytes: []const u8,
    digest: []const u8,

    fn of(arena: Allocator, bytes: []const u8) !Blob {
        var sum: [32]u8 = undefined;
        std.crypto.hash.sha2.Sha256.hash(bytes, &sum, .{});
        return .{ .bytes = bytes, .digest = try std.fmt.allocPrint(arena, "sha256:{x}", .{&sum}) };
    }

    fn path(self: Blob, arena: Allocator) ![]const u8 {
        return std.fmt.allocPrint(arena, "blobs/sha256/{s}", .{self.digest["sha256:".len..]});
    }
};

/// The configuration of the image: what it runs, and the digest of its layer (the layer is not compressed, so the
/// digest of the tar is also its `diff_id`).
fn configJson(arena: Allocator, image: Image, layer_digest: []const u8) ![]const u8 {
    var out: std.Io.Writer.Allocating = .init(arena);
    var json: std.json.Stringify = .{ .writer = &out.writer };
    try json.beginObject();
    try field(&json, "created", "1970-01-01T00:00:00Z");
    try field(&json, "architecture", image.architecture);
    try field(&json, "os", "linux");
    try json.objectField("config");
    try json.beginObject();
    if (image.user.len > 0) try field(&json, "User", image.user);
    try field(&json, "Entrypoint", image.entrypoint);
    if (image.cmd.len > 0) try field(&json, "Cmd", image.cmd);
    if (image.env.len > 0) try field(&json, "Env", image.env);
    if (image.workdir.len > 0) try field(&json, "WorkingDir", image.workdir);
    if (image.ports.len > 0) {
        try json.objectField("ExposedPorts");
        try json.beginObject();
        for (image.ports) |port| {
            try json.objectField(try std.fmt.allocPrint(arena, "{d}/tcp", .{port}));
            try json.beginObject();
            try json.endObject();
        }
        try json.endObject();
    }
    try json.endObject();
    try json.objectField("rootfs");
    try json.beginObject();
    try field(&json, "type", "layers");
    try field(&json, "diff_ids", &[_][]const u8{layer_digest});
    try json.endObject();
    try json.endObject();
    return out.written();
}

fn manifestJson(arena: Allocator, config: Blob, layer: Blob) ![]const u8 {
    var out: std.Io.Writer.Allocating = .init(arena);
    var json: std.json.Stringify = .{ .writer = &out.writer };
    try json.beginObject();
    try field(&json, "schemaVersion", 2);
    try field(&json, "mediaType", "application/vnd.oci.image.manifest.v1+json");
    try json.objectField("config");
    try descriptor(&json, "application/vnd.oci.image.config.v1+json", config);
    try json.objectField("layers");
    try json.beginArray();
    try descriptor(&json, "application/vnd.oci.image.layer.v1.tar", layer);
    try json.endArray();
    try json.endObject();
    return out.written();
}

/// The index of the layout: the one manifest, named as `docker load` (`io.containerd.image.name`, the whole name of
/// the registry) and the layout (`org.opencontainers.image.ref.name`, the tag) read it.
fn indexJson(arena: Allocator, image: Image, manifest: Blob, tag: []const u8) ![]const u8 {
    var out: std.Io.Writer.Allocating = .init(arena);
    var json: std.json.Stringify = .{ .writer = &out.writer };
    try json.beginObject();
    try field(&json, "schemaVersion", 2);
    try field(&json, "mediaType", "application/vnd.oci.image.index.v1+json");
    try json.objectField("manifests");
    try json.beginArray();
    try json.beginObject();
    try field(&json, "mediaType", "application/vnd.oci.image.manifest.v1+json");
    try field(&json, "digest", manifest.digest);
    try field(&json, "size", manifest.bytes.len);
    try json.objectField("annotations");
    try json.beginObject();
    try field(&json, "io.containerd.image.name", try std.fmt.allocPrint(arena, "docker.io/library/{s}", .{image.name}));
    try field(&json, "org.opencontainers.image.ref.name", tag);
    try json.endObject();
    try json.objectField("platform");
    try json.beginObject();
    try field(&json, "architecture", image.architecture);
    try field(&json, "os", "linux");
    try json.endObject();
    try json.endObject();
    try json.endArray();
    try json.endObject();
    return out.written();
}

/// The `manifest.json` of `docker save`: the configuration, the tag and the layers by their paths in the archive.
fn dockerManifest(arena: Allocator, image: Image, config: Blob, layer: Blob) ![]const u8 {
    var out: std.Io.Writer.Allocating = .init(arena);
    var json: std.json.Stringify = .{ .writer = &out.writer };
    try json.beginArray();
    try json.beginObject();
    try field(&json, "Config", try config.path(arena));
    try field(&json, "RepoTags", &[_][]const u8{image.name});
    try field(&json, "Layers", &[_][]const u8{try layer.path(arena)});
    try json.endObject();
    try json.endArray();
    return out.written();
}

fn descriptor(json: *std.json.Stringify, media_type: []const u8, blob: Blob) !void {
    try json.beginObject();
    try field(json, "mediaType", media_type);
    try field(json, "digest", blob.digest);
    try field(json, "size", blob.bytes.len);
    try json.endObject();
}

fn field(json: *std.json.Stringify, name: []const u8, value: anytype) !void {
    try json.objectField(name);
    try json.write(value);
}

/// A tar (ustar) of `entries`, sorted by path, ended by two empty blocks.
pub fn tar(arena: Allocator, entries: []Entry) ![]u8 {
    std.mem.sort(Entry, entries, {}, struct {
        fn less(_: void, a: Entry, b: Entry) bool {
            return std.mem.lessThan(u8, a.path, b.path);
        }
    }.less);
    var out: std.ArrayList(u8) = .empty;
    for (entries) |entry| {
        const data = switch (entry.kind) {
            .file => |bytes| bytes,
            .directory, .link => "",
        };
        try out.appendSlice(arena, &try header(entry, data.len));
        try out.appendSlice(arena, data);
        try out.appendNTimes(arena, 0, padding(data.len));
    }
    try out.appendNTimes(arena, 0, 2 * block);
    return out.items;
}

/// Bytes of a block of a tar: a header takes one, and the data of a file is padded to whole ones.
const block = 512;

fn padding(size: usize) usize {
    return (block - size % block) % block;
}

/// What the header of ustar has no room for.
pub const Error = error{ PathTooLong, LinkTooLong };

/// The header block of `entry`: a path past 100 bytes goes, up to a `/`, in the prefix of ustar (155 bytes). The
/// owner is `uid` for the user and the group alike.
fn header(entry: Entry, size: usize) Error![block]u8 {
    var bytes: [block]u8 = @splat(0);
    var path_buffer: [block]u8 = undefined;
    const path = switch (entry.kind) {
        .directory => std.fmt.bufPrint(&path_buffer, "{s}/", .{entry.path}) catch return error.PathTooLong,
        .file, .link => entry.path,
    };
    const split = try splitPath(path);
    @memcpy(bytes[0..split.name.len], split.name);
    @memcpy(bytes[345 .. 345 + split.prefix.len], split.prefix);
    octal(bytes[100..108], entry.mode);
    octal(bytes[108..116], entry.uid);
    octal(bytes[116..124], entry.uid);
    octal(bytes[124..136], size);
    octal(bytes[136..148], 0);
    bytes[156] = switch (entry.kind) {
        .file => '0',
        .link => '2',
        .directory => '5',
    };
    if (entry.kind == .link) {
        const target = entry.kind.link;
        if (target.len > 100) return error.LinkTooLong;
        @memcpy(bytes[157 .. 157 + target.len], target);
    }
    @memcpy(bytes[257..265], "ustar\x0000");
    // The checksum is the sum of the bytes with its own field as spaces, in six digits, a NUL and a space.
    @memset(bytes[148..156], ' ');
    var sum: usize = 0;
    for (bytes) |byte| sum += byte;
    octal(bytes[148..155], sum);
    return bytes;
}

/// A path in the two fields of the ustar header, without the `/` between them; `prefix` is empty when `name` is enough.
const Split = struct { prefix: []const u8, name: []const u8 };

/// `path` as the name (up to 100 bytes) and the prefix (up to 155) of ustar, split at a `/`.
fn splitPath(path: []const u8) Error!Split {
    if (path.len <= 100) return .{ .prefix = "", .name = path };
    const body = std.mem.trimEnd(u8, path, "/");
    var at = body.len;
    while (std.mem.findScalarLast(u8, body[0..at], '/')) |slash| : (at = slash) {
        if (path.len - slash - 1 > 100) return error.PathTooLong;
        if (slash <= 155) return .{ .prefix = path[0..slash], .name = path[slash + 1 ..] };
    }
    return error.PathTooLong;
}

/// `value` in octal, padded with zeros to fill `into` but its last byte, which is the NUL that ends it.
fn octal(into: []u8, value: usize) void {
    var rest = value;
    var at = into.len - 1;
    into[at] = 0;
    while (at > 0) {
        at -= 1;
        into[at] = '0' + @as(u8, @intCast(rest & 7));
        rest >>= 3;
    }
}

/// `count` times `char`, for the tests.
fn repeat(comptime char: u8, comptime count: usize) *const [count]u8 {
    const bytes: [count]u8 = @splat(char);
    return &bytes;
}

test "a CPU of Zig is named as OCI names it" {
    try std.testing.expectEqualStrings("amd64", architecture("x86_64").?);
    try std.testing.expectEqualStrings("arm64", architecture("aarch64").?);
    try std.testing.expectEqual(null, architecture("riscv64"));
}

test "the entries of a tree go under the prefix, with its directories, and keep what is executable" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var children = [_]squashfs.Node{.{ .name = "messages.properties", .kind = .{ .file = .{ .data = "a=b", .executable = false } } }};
    const nodes = [_]squashfs.Node{
        .{ .name = "dracma", .kind = .{ .file = .{ .data = "binary", .executable = true } } },
        .{ .name = "resources", .kind = .{ .directory = &children } },
        .{ .name = "current", .kind = .{ .link = "dracma" } },
    };
    var list: std.ArrayList(Entry) = .empty;
    try fromNodes(arena, &list, "opt/dracma", &nodes);
    const paths = [_][]const u8{ "opt", "opt/dracma", "opt/dracma/dracma", "opt/dracma/resources", "opt/dracma/resources/messages.properties", "opt/dracma/current" };
    try std.testing.expectEqual(paths.len, list.items.len);
    for (paths, list.items) |path, entry| try std.testing.expectEqualStrings(path, entry.path);
    try std.testing.expectEqual(0o755, list.items[2].mode);
    try std.testing.expectEqual(0o644, list.items[4].mode);
    try std.testing.expectEqualStrings("dracma", list.items[5].kind.link);
}

test "the tar holds the entries sorted, padded to blocks, read back by the tar of std" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const long = "opt/" ++ repeat('d', 60) ++ "/" ++ repeat('e', 60) ++ "/file";
    var entries = [_]Entry{
        .{ .path = "tmp", .mode = 0o1777, .kind = .directory },
        .{ .path = "opt/dracma/dracma", .kind = .{ .file = "binary" } },
        .{ .path = "opt/dracma/link", .kind = .{ .link = "dracma" } },
        .{ .path = "opt", .kind = .directory },
        .{ .path = long, .mode = 0o644, .uid = 65532, .kind = .{ .file = repeat('x', 513) } },
    };
    const bytes = try tar(arena, &entries);
    try std.testing.expectEqual(0, bytes.len % block);
    try std.testing.expectEqualStrings("opt", entries[0].path);

    var reader: std.Io.Reader = .fixed(bytes);
    var name: [std.fs.max_path_bytes]u8 = undefined;
    var link: [std.fs.max_path_bytes]u8 = undefined;
    var files = std.tar.Iterator.init(&reader, .{ .file_name_buffer = &name, .link_name_buffer = &link });
    const opt = (try files.next()).?;
    try std.testing.expectEqualStrings("opt/", opt.name);
    try std.testing.expectEqual(.directory, opt.kind);
    const deep = (try files.next()).?;
    try std.testing.expectEqualStrings(long, deep.name);
    try std.testing.expectEqual(513, deep.size);
    try std.testing.expectEqual(0o644, deep.mode);
    var contents: std.Io.Writer.Allocating = .init(arena);
    try files.streamRemaining(deep, &contents.writer);
    try std.testing.expectEqualStrings(repeat('x', 513), contents.written());
    const binary = (try files.next()).?;
    try std.testing.expectEqualStrings("opt/dracma/dracma", binary.name);
    try std.testing.expectEqual(0o755, binary.mode);
    const symlink = (try files.next()).?;
    try std.testing.expectEqual(.sym_link, symlink.kind);
    try std.testing.expectEqualStrings("dracma", symlink.link_name);
    const tmp = (try files.next()).?;
    try std.testing.expectEqualStrings("tmp/", tmp.name);
    try std.testing.expectEqual(0o1777, tmp.mode);
    try std.testing.expectEqual(null, try files.next());
    // The owner of the long file (its header is the second block) and the date 0.
    try std.testing.expectEqualStrings("0177774\x00", bytes[block + 108 .. block + 116]);
    try std.testing.expectEqualStrings("0177774\x00", bytes[block + 116 .. block + 124]);
    try std.testing.expectEqualStrings("00000000000\x00", bytes[136..148]);
}

test "a path or a link that ustar cannot hold is refused" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var name_too_long = [_]Entry{.{ .path = "a/" ++ repeat('n', 101), .kind = .{ .file = "" } }};
    try std.testing.expectError(error.PathTooLong, tar(arena, &name_too_long));
    var no_slash = [_]Entry{.{ .path = repeat('n', 120), .kind = .{ .file = "" } }};
    try std.testing.expectError(error.PathTooLong, tar(arena, &no_slash));
    var prefix_too_long = [_]Entry{.{ .path = repeat('p', 160) ++ "/name", .kind = .{ .file = "" } }};
    try std.testing.expectError(error.PathTooLong, tar(arena, &prefix_too_long));
    var link_too_long = [_]Entry{.{ .path = "l", .kind = .{ .link = repeat('t', 101) } }};
    try std.testing.expectError(error.LinkTooLong, tar(arena, &link_too_long));
}

test "the archive is the OCI layout and the manifest of docker save, with digests that match the blobs" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var entries = [_]Entry{.{ .path = "opt/dracma/dracma", .kind = .{ .file = "binary" } }};
    const image: Image = .{
        .name = "dracma-server:1.0",
        .architecture = "arm64",
        .entrypoint = &.{"/opt/dracma/dracma"},
        .cmd = &.{"server"},
        .env = &.{"HOME=/tmp"},
        .user = "65532:65532",
        .workdir = "/opt/dracma",
        .ports = &.{5000},
    };
    const bytes = try archive(arena, image, &entries);

    var files: std.StringHashMapUnmanaged([]const u8) = .empty;
    var reader: std.Io.Reader = .fixed(bytes);
    var name: [std.fs.max_path_bytes]u8 = undefined;
    var link: [std.fs.max_path_bytes]u8 = undefined;
    var items = std.tar.Iterator.init(&reader, .{ .file_name_buffer = &name, .link_name_buffer = &link });
    while (try items.next()) |item| {
        var contents: std.Io.Writer.Allocating = .init(arena);
        try items.streamRemaining(item, &contents.writer);
        try files.put(arena, try arena.dupe(u8, item.name), contents.written());
    }
    try std.testing.expectEqualStrings("{\"imageLayoutVersion\":\"1.0.0\"}", files.get("oci-layout").?);
    for ([_][]const u8{ "blobs/", "blobs/sha256/", "index.json", "manifest.json" }) |path| try std.testing.expect(files.contains(path));
    try std.testing.expectEqual(8, files.count());

    // Every blob is named by its digest.
    var it = files.iterator();
    while (it.next()) |file| {
        if (!std.mem.startsWith(u8, file.key_ptr.*, "blobs/sha256/") or file.value_ptr.len == 0) continue;
        const blob = try Blob.of(arena, file.value_ptr.*);
        try std.testing.expectEqualStrings(file.key_ptr.*["blobs/sha256/".len..], blob.digest["sha256:".len..]);
    }

    const Descriptor = struct { mediaType: []const u8, digest: []const u8, size: usize };
    const Index = struct { manifests: []const struct {
        digest: []const u8,
        annotations: struct { @"io.containerd.image.name": []const u8, @"org.opencontainers.image.ref.name": []const u8 },
        platform: struct { architecture: []const u8, os: []const u8 },
    } };
    const options: std.json.ParseOptions = .{ .ignore_unknown_fields = true };
    const index = try std.json.parseFromSliceLeaky(Index, arena, files.get("index.json").?, options);
    const named = index.manifests[0];
    try std.testing.expectEqualStrings("docker.io/library/dracma-server:1.0", named.annotations.@"io.containerd.image.name");
    try std.testing.expectEqualStrings("1.0", named.annotations.@"org.opencontainers.image.ref.name");
    try std.testing.expectEqualStrings("arm64", named.platform.architecture);

    const Manifest = struct { config: Descriptor, layers: []const Descriptor };
    const manifest_path = try std.fmt.allocPrint(arena, "blobs/sha256/{s}", .{named.digest["sha256:".len..]});
    const manifest = try std.json.parseFromSliceLeaky(Manifest, arena, files.get(manifest_path).?, options);
    try std.testing.expectEqualStrings("application/vnd.oci.image.layer.v1.tar", manifest.layers[0].mediaType);

    const Config = struct {
        architecture: []const u8,
        config: struct {
            User: []const u8,
            Entrypoint: []const []const u8,
            Cmd: []const []const u8,
            Env: []const []const u8,
            WorkingDir: []const u8,
            ExposedPorts: struct { @"5000/tcp": struct {} },
        },
        rootfs: struct { diff_ids: []const []const u8 },
    };
    const config_path = try std.fmt.allocPrint(arena, "blobs/sha256/{s}", .{manifest.config.digest["sha256:".len..]});
    const config = try std.json.parseFromSliceLeaky(Config, arena, files.get(config_path).?, options);
    try std.testing.expectEqualStrings("65532:65532", config.config.User);
    try std.testing.expectEqualStrings("server", config.config.Cmd[0]);
    try std.testing.expectEqualStrings(manifest.layers[0].digest, config.rootfs.diff_ids[0]);
    const layer_path = try std.fmt.allocPrint(arena, "blobs/sha256/{s}", .{manifest.layers[0].digest["sha256:".len..]});
    try std.testing.expectEqual(manifest.layers[0].size, files.get(layer_path).?.len);

    const Docker = []const struct { Config: []const u8, RepoTags: []const []const u8, Layers: []const []const u8 };
    const docker = try std.json.parseFromSliceLeaky(Docker, arena, files.get("manifest.json").?, options);
    try std.testing.expectEqualStrings(config_path, docker[0].Config);
    try std.testing.expectEqualStrings("dracma-server:1.0", docker[0].RepoTags[0]);
    try std.testing.expectEqualStrings(layer_path, docker[0].Layers[0]);
}

test "an image without a user, a command or ports leaves them out; a name without a tag is latest" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var entries = [_]Entry{};
    const bytes = try archive(arena, .{ .name = "bare", .architecture = "amd64", .entrypoint = &.{"/x"} }, &entries);
    try std.testing.expect(std.mem.find(u8, bytes, "\"org.opencontainers.image.ref.name\":\"latest\"") != null);
    for ([_][]const u8{ "\"User\"", "\"Cmd\"", "\"Env\"", "\"WorkingDir\"", "\"ExposedPorts\"" }) |key| {
        try std.testing.expect(std.mem.find(u8, bytes, key) == null);
    }
}
