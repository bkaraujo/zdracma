//! The lock-free stacks (Treiber) of an `ObjectPool`: indices of its slots, linked through `links`, with a tag in the head
//! against ABA.
const std = @import("std");

const atomics = @import("concurrency/atomics.zig");
const types = @import("concurrency/object_pool/types.zig");

pub fn push(self: *types.IndexStack, links: []std.atomic.Value(u32), index: u32) void {
    var head = self.head.load(.seq_cst);
    while (true) {
        links[index].store(@truncate(head), .monotonic);
        const new = (tagOf(head) +% 1) << 32 | (index + 1);
        head = atomics.swap(u64, &self.head, head, new, .seq_cst) orelse return;
    }
}

pub fn pop(self: *types.IndexStack, links: []std.atomic.Value(u32)) ?u32 {
    var head = self.head.load(.seq_cst);
    while (true) {
        const top: u32 = @truncate(head);
        if (top == 0) return null;
        const new = (tagOf(head) +% 1) << 32 | links[top - 1].load(.monotonic);
        head = atomics.swap(u64, &self.head, head, new, .seq_cst) orelse return top - 1;
    }
}

fn tagOf(head: u64) u64 {
    return head >> 32;
}
