//! The type of `serializer/emission`. The functions are in `emission.zig`; what depends on the `T` of `ValueEmitter(T)` is
//! written in the type.

/// A Zig value as an emitter: `build(a, ValueEmitter(@TypeOf(v)){ .value = v }, .replace)`.
pub fn ValueEmitter(comptime T: type) type {
    const events = @import("serializer/event/types.zig");
    return struct {
        value: T,

        pub fn emit(self: @This(), p: events.Processor) events.Error!void {
            const emission = @import("serializer/emission/emission.zig");
            try emission.emitValue(p, self.value);
        }
    };
}
