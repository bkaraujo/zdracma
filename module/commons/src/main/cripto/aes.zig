//! AES in CBC, as the documents use it.
//!
//! The interface of `cripto/aes/`, read as `cripto.aes`.
const cbc = @import("cripto/aes/cbc.zig");
pub const decrypt = cbc.decrypt;
pub const unwrap = cbc.unwrap;
const types = @import("cripto/aes/types.zig");
pub const Error = types.Error;
