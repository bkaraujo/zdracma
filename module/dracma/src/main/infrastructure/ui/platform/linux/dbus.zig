//! The little of D-Bus the client speaks, to ask the desktop's portal whether the system prefers dark: the
//! authentication by the user's id, a method call whose arguments are strings, and the reply's serial and body. Little
//! endian only (what the bus answers on the machines the client runs on); nothing here touches a socket.
//!
//! The interface of `platform/linux/dbus/`, for the rest of `platform/`.
const dbus = @import("infrastructure/ui/platform/linux/dbus/dbus.zig");
pub const accepted = dbus.accepted;
pub const auth = dbus.auth;
pub const begin = dbus.begin;
pub const dark = dbus.dark;
pub const hello = dbus.hello;
pub const methodCall = dbus.methodCall;
pub const read = dbus.read;
pub const read_scheme = dbus.read_scheme;
pub const socketPath = dbus.socketPath;
pub const variantNumber = dbus.variantNumber;
const dbus_types = @import("infrastructure/ui/platform/linux/dbus/types.zig");
pub const Call = dbus_types.Call;
pub const Error = dbus_types.Error;
pub const Message = dbus_types.Message;
