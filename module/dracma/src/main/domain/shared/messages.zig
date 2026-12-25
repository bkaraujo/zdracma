//! The messages of the business, by the keys its errors carry; client and server translate them. The files are
//! outside the binary; `infrastructure/config/message_files.zig` reads them.
const std = @import("std");

const i18n = @import("commons/i18n.zig");

comptime {
    i18n.check(@embedFile("pt_BR.properties"), @embedFile("en_US.properties"));
}

/// The messages in Portuguese as the binary was built with them: what the web client shows for a refusal.
pub const portuguese = @embedFile("pt_BR.properties");
