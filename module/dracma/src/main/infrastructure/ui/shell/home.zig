//! Where this device keeps its ledger: `$XDG_DATA_HOME/dracma`, else `$HOME/.local/share/dracma`; and the ids of the
//! device and of its ledger there, made on the first run (`device.id`, `ledger.id`, 36 characters each).
const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;

const ids = @import("domain/shared.zig").id;
const Id = ids.Id;

/// The file with the id of this device.
pub const device_file = "device.id";
/// The file with the id of the ledger of this device.
pub const ledger_file = "ledger.id";

/// A file of an id that is not one: never replaced, the ledger it names would be lost.
pub const Error = error{Corrupt};

/// The ids kept in the directory: of this device and of its ledger.
pub const Home = struct { device: Id, ledger: Id };

/// The directory, from the values of `XDG_DATA_HOME` and `HOME`; null without either.
pub fn path(a: Allocator, data_home: ?[]const u8, home: ?[]const u8) Allocator.Error!?[]const u8 {
    if (data_home) |data| {
        if (data.len > 0) return try std.fs.path.join(a, &.{ data, "dracma" });
    }
    const user = home orelse return null;
    if (user.len == 0) return null;
    return try std.fs.path.join(a, &.{ user, ".local", "share", "dracma" });
}

/// The ids kept in `dir`; the missing ones are made and written.
pub fn load(io: Io, dir: Io.Dir, scratch: Allocator) !Home {
    return .{ .device = try idIn(io, dir, scratch, device_file), .ledger = try idIn(io, dir, scratch, ledger_file) };
}

fn idIn(io: Io, dir: Io.Dir, scratch: Allocator, name: []const u8) !Id {
    const found = dir.readFileAlloc(io, name, scratch, .limited(64)) catch |err| switch (err) {
        error.FileNotFound => return written(io, dir, name),
        else => return err,
    };
    return ids.parse(std.mem.trim(u8, found, " \r\n")) orelse error.Corrupt;
}

fn written(io: Io, dir: Io.Dir, name: []const u8) !Id {
    const id = ids.random(io);
    var text: [36]u8 = undefined;
    try dir.writeFile(io, .{ .sub_path = name, .data = ids.text(id, &text) });
    return id;
}
