//! Client side of SCRAM-SHA-256 (RFC 5802 / 7677), without channel binding, as PostgreSQL asks for it.
//!
//! The interface of `cripto/scram/`, read as `cripto.scram`.
const types = @import("cripto/scram/types.zig");
pub const Client = types.Client;
pub const Error = types.Error;
pub const default_rounds = types.default_rounds;
pub const max_rounds = types.max_rounds;
pub const mechanism = types.mechanism;
pub const verifier_max = types.verifier_max;
const verifiers = @import("cripto/scram/verifier.zig");
pub const verifier = verifiers.verifier;
