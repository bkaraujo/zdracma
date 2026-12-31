//! The types of `projects/project`.
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;

/// The keys of the messages a refused name gives: projects and groups have the same rules and texts of their own.
pub const Keys = struct { required: []const u8, too_long: []const u8, repeated: []const u8 };

/// A name asked for and whose it is: the one of the same id is not another with the name.
pub const Named = struct { id: Id, name: []const u8 };
