//! The types of `serializer/event`. Document events (SAX style): a source sends the structure of a document, in order, to a
//! `Processor`. A value is a `scalar`, a map (`startMap`, then `key` and its value per entry, then `endMap`) or a list
//! (`startList`, its values, `endList`). A document is one value, or none when it is empty.
//!
//! The functions are in the other files of the directory; a type names the ones that are its methods.
const depths = @import("serializer/event/depth.zig");
const processors = @import("serializer/event/processor.zig");

/// What stops a document halfway, from the source or from the processor.
pub const Error = error{
    OutOfMemory,
    /// The source is not valid; the emitter says where in its own `position`.
    Syntax,
    /// A printer was given a name its format cannot write (an XML element name).
    InvalidName,
    /// Events out of order (a key outside a map, a value with no key, a second document): a fault of the emitter.
    OutOfOrder,
};

/// Maps and lists a source may have one inside the other: the emitters are recursive, and a document from outside must not
/// take the stack of who reads it. Past it the document is `error.Syntax`.
pub const max_depth = 64;

/// How deep an emitter is, for `max_depth`.
pub const Depth = struct {
    open: usize = 0,

    pub const enter = depths.enter;
    pub const leave = depths.leave;
};

/// A value with nothing inside, as the source gives it.
pub const Scalar = union(enum) {
    null,
    boolean: bool,
    int: i64,
    float: f64,
    string: []const u8,
};

/// The receiver of the events, whatever its type. It borrows its target, which must outlive it.
pub const Processor = struct {
    ptr: *anyopaque,
    table: *const Table,

    /// One function per event; the first argument is always `ptr`.
    pub const Table = struct {
        start_map: *const fn (*anyopaque) Error!void,
        key: *const fn (*anyopaque, []const u8) Error!void,
        end_map: *const fn (*anyopaque) Error!void,
        start_list: *const fn (*anyopaque) Error!void,
        end_list: *const fn (*anyopaque) Error!void,
        scalar: *const fn (*anyopaque, Scalar) Error!void,
    };

    pub const from = processors.from;
    pub const startMap = processors.startMap;
    pub const key = processors.key;
    pub const endMap = processors.endMap;
    pub const startList = processors.startList;
    pub const endList = processors.endList;
    pub const scalar = processors.scalar;
};
