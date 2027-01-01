//! The types of `client/remote_access_facade`. The functions are in the other files of the directory; a type names the
//! ones that are its methods.
const std = @import("std");

const remotes = @import("infrastructure/http/client/remote.zig");
const Remote = remotes.Remote;
const remote_access_facade = @import("infrastructure/http/client/remote_access_facade/remote_access_facade.zig");

/// Owns the login and the name of the user, not `remote`.
pub const RemoteAccessFacade = struct {
    remote: *Remote,
    /// The user of the open session, as the screens keep it.
    login: std.ArrayList(u8) = .empty,
    name: std.ArrayList(u8) = .empty,

    pub const deinit = remote_access_facade.deinit;
    pub const facade = remote_access_facade.facade;
    pub const of = remote_access_facade.of;
    pub const keep = remote_access_facade.keep;
    pub const write = remote_access_facade.write;
    pub const writeAt = remote_access_facade.writeAt;
    pub const writeIn = remote_access_facade.writeIn;
    pub const read = remote_access_facade.read;
};
