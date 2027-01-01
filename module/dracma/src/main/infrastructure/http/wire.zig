//! The messages in Protocol Buffers that the server, the native client and the web client exchange, one namespace per subject;
//! `web_schema` writes from them the `wire.js` of the web client.
//!
//! The public API of `http/wire`: the files of `infrastructure/http/wire/` are private, and the build refuses them to
//! the rest of the code (`layer`).
pub const access = @import("infrastructure/http/wire/access_wire.zig");
pub const admin = @import("infrastructure/http/wire/admin_wire.zig");
pub const entry = @import("infrastructure/http/wire/entry_wire.zig");
pub const import = @import("infrastructure/http/wire/import_wire.zig");
pub const ledger = @import("infrastructure/http/wire/ledger_wire.zig");
pub const report = @import("infrastructure/http/wire/report_wire.zig");
pub const screen = @import("infrastructure/http/wire/screen_wire.zig");
pub const view = @import("infrastructure/http/wire/view_wire.zig");
pub const web_schema = @import("infrastructure/http/wire/web_schema.zig");
