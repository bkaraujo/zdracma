//! What `dracma` reads of `application.yaml`: `parse` gives the `Config`, under `dracma.server` (`threads`, `http`,
//! `persistence.database` and `persistence.pool`, `session`, `web`); under `dracma.client`, the server the client mode calls;
//! and, under `dracma.admin`, who may enter the administrator mode and for how long. `message_files` reads the messages from
//! the directory the file says.
//!
//! Shared by every layer, which may all import it; it knows only `commons` and `domain/shared.zig`. This file is the public
//! API: the files of `config/` are private, and the build refuses them to the rest of the code (`layer`).
const connection = @import("config/connection.zig");
pub const endpoint = connection.endpoint;
pub const message_files = @import("config/message_files.zig");
const reading = @import("config/reading.zig");
pub const parse = reading.parse;
const types = @import("config/types.zig");
pub const Admin = types.Admin;
pub const Client = types.Client;
pub const Config = types.Config;
pub const Database = types.Database;
pub const Endpoint = types.Endpoint;
pub const Error = types.Error;
pub const Http = types.Http;
pub const Session = types.Session;
pub const Web = types.Web;
pub const default_reload_pause_s = types.default_reload_pause_s;
pub const reload_pause = types.reload_pause;
