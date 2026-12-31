//! Identifiers of 16 bytes (version 4); the text of 36 characters is only for messages and logs.
//!
//! The interface of `shared/id/`, read as `shared.id`.
const identifier = @import("domain/shared/id/identifier.zig");
pub const eql = identifier.eql;
pub const parse = identifier.parse;
pub const random = identifier.random;
pub const text = identifier.text;
const types = @import("domain/shared/id/types.zig");
pub const Id = types.Id;
pub const Source = types.Source;
