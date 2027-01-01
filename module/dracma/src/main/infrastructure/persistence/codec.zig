//! The canonical binary of an event: the same event gives the same bytes. Little-endian; version, tag, header, payload.
//! A structure is its fields in order; a date, days since 1970 in an `i32`; text and lists, a `u16` length; an
//! optional, a `u8` 0 or 1 before the value.
//!
//! The interface of `persistence/codec/`, read as `persistence.codec`.
const codec = @import("infrastructure/persistence/codec/codec.zig");
pub const decode = codec.decode;
pub const encode = codec.encode;
pub const text_max = codec.text_max;
pub const version = codec.version;
const types = @import("infrastructure/persistence/codec/types.zig");
pub const DecodeError = types.DecodeError;
pub const EncodeError = types.EncodeError;
