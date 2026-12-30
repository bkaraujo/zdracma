//! The types of `serializer/document`. The functions are in the other files of the directory; a type names the ones that are
//! its methods.
const documents = @import("serializer/document/document.zig");
const scalars = @import("serializer/document/scalars.zig");
const Value = @import("serializer/tree/types.zig").Value;

/// Why a value is not of the type asked, by a query or by the binding of structs.
pub const DocumentError = error{
    OutOfMemory,
    /// Text or a value that is not a number, or does not fit the type.
    InvalidNumber,
    /// A boolean, enum name or scalar that is not what was asked for.
    InvalidValue,
    /// A struct field that is absent and has no default.
    MissingField,
    /// A map where a list was needed, a list where a scalar was, and so on.
    TypeMismatch,
};

/// `wire`: text as it came (JSON, XML). `config`: text is trimmed first (YAML).
pub const Policy = enum {
    wire,
    config,

    pub const read = scalars.read;
};

/// A tree, or a part of one, and how its text is read; cheap to copy.
pub const Document = struct {
    root: ?Value,
    policy: Policy,

    pub const of = documents.of;
    pub const isEmpty = documents.isEmpty;
    pub const find = documents.find;
    pub const contains = documents.contains;
    pub const subtree = documents.subtree;
    pub const keys = documents.keys;
    pub const list = documents.list;
    pub const asString = documents.asString;
    pub const asInt = documents.asInt;
    pub const asFloat = documents.asFloat;
    pub const asBool = documents.asBool;
    pub const asEnum = documents.asEnum;
    pub const as = documents.as;
    pub const asAt = documents.asAt;
};
