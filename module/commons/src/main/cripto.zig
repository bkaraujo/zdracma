//! Cryptography the standard library doesn't have ready, each algorithm a namespace: `scram`, the sign-in of PostgreSQL;
//! `aes`, in CBC, and `rc4`, of the documents.
//!
//! The public API of `cripto`: the files of `cripto/` are private.
pub const aes = @import("cripto/aes.zig");
pub const rc4 = @import("cripto/rc4/rc4.zig");
pub const scram = @import("cripto/scram.zig");
