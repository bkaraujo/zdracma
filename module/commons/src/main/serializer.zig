//! Documents, whatever their format: a source sends events to a `Processor`, which writes them in a format or, as the
//! `TreeProcessor`, builds the `Value` that a `Document` queries by path and binds to Zig types. The formats are in `lang/`.
//! See `serializer/AGENTS.md` for how they are used.
//!
//! This file is the public API; the files of `serializer/`, a directory for each part, are private, and the build refuses
//! them to the rest of the code (`layer`).
const documents = @import("serializer/document/types.zig");
pub const Document = documents.Document;
pub const DocumentError = documents.DocumentError;
pub const Policy = documents.Policy;
const emission = @import("serializer/emission/emission.zig");
pub const build = emission.build;
pub const emitTree = emission.emitTree;
pub const emitValue = emission.emitValue;
pub const valueOf = emission.valueOf;
const emitters = @import("serializer/emission/types.zig");
pub const ValueEmitter = emitters.ValueEmitter;
const events = @import("serializer/event/types.zig");
pub const Depth = events.Depth;
pub const Error = events.Error;
pub const Processor = events.Processor;
pub const Scalar = events.Scalar;
pub const max_depth = events.max_depth;
const outputs = @import("serializer/output/types.zig");
pub const Output = outputs.Output;
const trees = @import("serializer/tree/types.zig");
pub const Entry = trees.Entry;
pub const Repeated = trees.Repeated;
pub const TreeProcessor = trees.TreeProcessor;
pub const Value = trees.Value;
