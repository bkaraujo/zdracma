//! The functions of `Processor`: each hands the event to the target.
const types = @import("serializer/event/types.zig");

/// A processor over `target`, a pointer to a struct with `startMap`, `key`, `endMap`, `startList`, `endList` and `scalar`.
pub fn from(target: anytype) types.Processor {
    const T = @typeInfo(@TypeOf(target)).pointer.child;
    // The functions of the table for `T`: each gives `ptr` its type back and calls the method of the same name.
    const Bridge = struct {
        fn self(ptr: *anyopaque) *T {
            return @ptrCast(@alignCast(ptr));
        }
        fn startMap(ptr: *anyopaque) types.Error!void {
            return self(ptr).startMap();
        }
        fn key(ptr: *anyopaque, name: []const u8) types.Error!void {
            return self(ptr).key(name);
        }
        fn endMap(ptr: *anyopaque) types.Error!void {
            return self(ptr).endMap();
        }
        fn startList(ptr: *anyopaque) types.Error!void {
            return self(ptr).startList();
        }
        fn endList(ptr: *anyopaque) types.Error!void {
            return self(ptr).endList();
        }
        fn scalar(ptr: *anyopaque, value: types.Scalar) types.Error!void {
            return self(ptr).scalar(value);
        }
        const table: types.Processor.Table = .{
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

pub fn startMap(self: types.Processor) types.Error!void {
    return self.table.start_map(self.ptr);
}

/// The key of the next value of the open map; always text.
pub fn key(self: types.Processor, name: []const u8) types.Error!void {
    return self.table.key(self.ptr, name);
}

pub fn endMap(self: types.Processor) types.Error!void {
    return self.table.end_map(self.ptr);
}

pub fn startList(self: types.Processor) types.Error!void {
    return self.table.start_list(self.ptr);
}

pub fn endList(self: types.Processor) types.Error!void {
    return self.table.end_list(self.ptr);
}

pub fn scalar(self: types.Processor, value: types.Scalar) types.Error!void {
    return self.table.scalar(self.ptr, value);
}
