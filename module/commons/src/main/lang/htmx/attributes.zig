//! The `hx-*` attributes that take more than a text as it is, and `verb`, which makes the others.
const html = @import("lang/html.zig");
const types = @import("lang/htmx/types.zig");
const json = @import("lang/json.zig");

/// The function of an attribute whose value is the text given.
pub fn verb(comptime attribute_name: []const u8) *const fn ([]const u8) html.Attribute {
    return struct {
        fn make(text: []const u8) html.Attribute {
            return html.attr(attribute_name, text);
        }
    }.make;
}

pub fn hxSwap(style: types.HxSwap) html.Attribute {
    return html.attr("hx-swap", style.token());
}

pub fn hxSwapSpec(b: *html.Builder, spec: types.SwapSpec) html.Attribute {
    const text = spec.token(b.allocator) catch return failed(b);
    return html.attr("hx-swap", text);
}

pub fn hxSwapOob(b: *html.Builder, style: types.HxSwap, selector: []const u8) html.Attribute {
    return html.attr("hx-swap-oob", b.concat(b.concat(style.token(), ":"), selector));
}

pub fn hxSync(b: *html.Builder, selector: []const u8, strategy: types.HxSync) html.Attribute {
    return html.attr("hx-sync", b.concat(b.concat(selector, ":"), strategy.token()));
}

/// `htmx_event` makes it `hx-on::<event>` (the `htmx:` events). The name is checked as any attribute.
pub fn hxOn(b: *html.Builder, event: []const u8, script: []const u8, htmx_event: bool) html.Attribute {
    const prefix = if (htmx_event) "hx-on::" else "hx-on:";
    return b.dynamicAttr(b.concat(prefix, event), script);
}

pub fn hxVals(b: *html.Builder, values: anytype) html.Attribute {
    const text = json.write(b.allocator, values, false) catch return failed(b);
    return html.attr("hx-vals", text);
}

pub fn hxHeaders(b: *html.Builder, values: anytype) html.Attribute {
    const text = json.write(b.allocator, values, false) catch return failed(b);
    return html.attr("hx-headers", text);
}

fn failed(b: *html.Builder) html.Attribute {
    b.record(error.OutOfMemory);
    return .{ .name = "hx-vals", .value = "" };
}
