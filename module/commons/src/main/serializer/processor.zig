//! Document events (SAX style): a source sends the structure of a document, in order, to a `Processor`.
//! A value is a `scalar`, a map (`startMap`, then `key` and its value per entry, then `endMap`) or a list
//! (`startList`, its values, `endList`). A document is one value, or none when it is empty.

const std = @import("std");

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

    pub fn enter(self: *Depth) error{Syntax}!void {
        if (self.open == max_depth) return error.Syntax;
        self.open += 1;
    }

    pub fn leave(self: *Depth) void {
        self.open -= 1;
    }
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

    /// A processor over `target`, a pointer to a struct with `startMap`, `key`, `endMap`, `startList`, `endList` and `scalar`.
    pub fn from(target: anytype) Processor {
        const T = @typeInfo(@TypeOf(target)).pointer.child;
        // The functions of the table for `T`: each gives `ptr` its type back and calls the method of the same name.
        const Bridge = struct {
            fn self(ptr: *anyopaque) *T {
                return @ptrCast(@alignCast(ptr));
            }
            fn startMap(ptr: *anyopaque) Error!void {
                return self(ptr).startMap();
            }
            fn key(ptr: *anyopaque, name: []const u8) Error!void {
                return self(ptr).key(name);
            }
            fn endMap(ptr: *anyopaque) Error!void {
                return self(ptr).endMap();
            }
            fn startList(ptr: *anyopaque) Error!void {
                return self(ptr).startList();
            }
            fn endList(ptr: *anyopaque) Error!void {
                return self(ptr).endList();
            }
            fn scalar(ptr: *anyopaque, value: Scalar) Error!void {
                return self(ptr).scalar(value);
            }
            const table: Table = .{
                .start_map = @This().startMap,
                .key = @This().key,
                .end_map = @This().endMap,
                .start_list = @This().startList,
                .end_list = @This().endList,
                .scalar = @This().scalar,
            };
        };
        return .{ .ptr = target, .table = &Bridge.table };
    }

    pub fn startMap(self: Processor) Error!void {
        return self.table.start_map(self.ptr);
    }

    /// The key of the next value of the open map; always text.
    pub fn key(self: Processor, name: []const u8) Error!void {
        return self.table.key(self.ptr, name);
    }

    pub fn endMap(self: Processor) Error!void {
        return self.table.end_map(self.ptr);
    }

    pub fn startList(self: Processor) Error!void {
        return self.table.start_list(self.ptr);
    }

    pub fn endList(self: Processor) Error!void {
        return self.table.end_list(self.ptr);
    }

    pub fn scalar(self: Processor, value: Scalar) Error!void {
        return self.table.scalar(self.ptr, value);
    }
};
