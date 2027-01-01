//! Opening the conversation with the X server: where it is (`DISPLAY`), the cookie that lets the client in (the
//! `Xauthority` file), the setup request and what the server answers (the ids the client may make, the screen, its
//! visual). All on bytes: the files and the socket are `system.zig`'s.
//!
//! The interface of `platform/x11/setup/`, for the rest of `platform/`.
const setups = @import("infrastructure/ui/platform/x11/setup/setup.zig");
pub const cookie_name = setups.cookie_name;
pub const findCookie = setups.findCookie;
pub const parse = setups.parse;
pub const parseDisplay = setups.parseDisplay;
pub const request = setups.request;
const types = @import("infrastructure/ui/platform/x11/setup/types.zig");
pub const Address = types.Address;
pub const Error = types.Error;
pub const Ids = types.Ids;
pub const Setup = types.Setup;
