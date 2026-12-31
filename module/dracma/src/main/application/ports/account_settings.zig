//! The preferences kept with the account of the user, so that they follow it to any device: the driven port of where they
//! are (`AccountStore`, the database) and the driving port of the screens (`AccountFacade`: the use case called here, or
//! the server of the client mode). Both are of the user of the session, and know nothing before Entrar.
const Allocator = @import("std").mem.Allocator;

const Named = @import("domain/preferences/settings.zig").Named;
const Refusal = @import("domain/shared.zig").refusal.Refusal;

/// The preferences of the user, in the scratch given.
const LoadFn = *const fn (*anyopaque, Allocator) anyerror![]const Named;

/// Where they are kept, as the adapter gives it: `context` is the adapter's.
pub const AccountStore = struct {
    context: *anyopaque,
    load_fn: LoadFn,
    keep_fn: *const fn (*anyopaque, []const Named) anyerror!void,

    /// Those the user set; none for one that set nothing.
    pub fn load(self: AccountStore, scratch: Allocator) ![]const Named {
        return self.load_fn(self.context, scratch);
    }

    /// Keeps `settings`, each in place of the one it had; the others stay as they are.
    pub fn keep(self: AccountStore, settings: []const Named) !void {
        return self.keep_fn(self.context, settings);
    }
};

/// What the screens ask: `context` is the implementation's.
pub const AccountFacade = struct {
    context: *anyopaque,
    load_fn: LoadFn,
    keep_fn: *const fn (*anyopaque, []const Named) ?Refusal,

    pub fn load(self: AccountFacade, scratch: Allocator) ![]const Named {
        return self.load_fn(self.context, scratch);
    }

    /// What was refused, or null; a storage or a server that fails is refused too.
    pub fn keep(self: AccountFacade, settings: []const Named) ?Refusal {
        return self.keep_fn(self.context, settings);
    }
};
