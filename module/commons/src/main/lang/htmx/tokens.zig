//! The exact text htmx reads for each option.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("lang/htmx/types.zig");

pub fn ofSwap(self: types.HxSwap) []const u8 {
    return switch (self) {
        .inner_html => "innerHTML",
        .outer_html => "outerHTML",
        .text_content => "textContent",
        .before_begin => "beforebegin",
        .after_begin => "afterbegin",
        .before_end => "beforeend",
        .after_end => "afterend",
        .delete => "delete",
        .none => "none",
    };
}

pub fn ofEdge(self: types.ScrollEdge) []const u8 {
    return @tagName(self);
}

pub fn ofSync(self: types.HxSync) []const u8 {
    return switch (self) {
        .drop => "drop",
        .abort => "abort",
        .replace => "replace",
        .queue_first => "queue first",
        .queue_last => "queue last",
        .queue_all => "queue all",
    };
}

/// `style` and modifiers joined by spaces, as `hx-swap` and `HX-Reswap` read them.
pub fn ofSpec(self: types.SwapSpec, a: Allocator) Allocator.Error![]const u8 {
    var parts: std.ArrayList([]const u8) = .empty;
    try parts.append(a, self.style.token());
    if (self.swap_ms) |ms| try parts.append(a, try std.fmt.allocPrint(a, "swap:{d}ms", .{ms}));
    if (self.settle_ms) |ms| try parts.append(a, try std.fmt.allocPrint(a, "settle:{d}ms", .{ms}));
    if (self.show) |edge| try parts.append(a, try std.fmt.allocPrint(a, "show:{s}", .{edge.token()}));
    if (self.scroll) |edge| try parts.append(a, try std.fmt.allocPrint(a, "scroll:{s}", .{edge.token()}));
    if (self.transition) try parts.append(a, "transition:true");
    if (self.ignore_title) try parts.append(a, "ignoreTitle:true");
    if (self.focus_scroll) |on| try parts.append(a, if (on) "focus-scroll:true" else "focus-scroll:false");
    return std.mem.join(a, " ", parts.items);
}
