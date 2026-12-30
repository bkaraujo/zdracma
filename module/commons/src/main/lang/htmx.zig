//! htmx: the `hx-*` attributes next to the HTML DSL, and reading and writing the `HX-*` headers. Reference: https://htmx.org/reference/
//!
//! Attribute names keep the prefix (`hx-get` is `hxGet`). A function that has to build text takes the HTML `Builder`, whose
//! memory it uses. `hxOn` takes JavaScript: never concatenate user data into it.

const std = @import("std");
const Allocator = std.mem.Allocator;

const html = @import("lang/html.zig");
const Attribute = html.Attribute;
const Builder = html.Builder;
const json = @import("lang/json.zig");
const pipeline = @import("serializer/pipeline.zig");
const events_api = @import("serializer/processor.zig");
const tree = @import("serializer/tree.zig");

/// The swap styles of `hx-swap`.
pub const HxSwap = enum {
    inner_html,
    outer_html,
    text_content,
    before_begin,
    after_begin,
    before_end,
    after_end,
    delete,
    none,

    /// The exact htmx text.
    pub fn token(self: HxSwap) []const u8 {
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
};

/// The edge that the `show` and `scroll` modifiers of a swap bring into view.
pub const ScrollEdge = enum {
    top,
    bottom,

    pub fn token(self: ScrollEdge) []const u8 {
        return @tagName(self);
    }
};

/// `hx-sync` strategies.
pub const HxSync = enum {
    drop,
    abort,
    replace,
    queue_first,
    queue_last,
    queue_all,

    pub fn token(self: HxSync) []const u8 {
        return switch (self) {
            .drop => "drop",
            .abort => "abort",
            .replace => "replace",
            .queue_first => "queue first",
            .queue_last => "queue last",
            .queue_all => "queue all",
        };
    }
};

/// A swap style and its modifiers; durations are milliseconds.
pub const SwapSpec = struct {
    style: HxSwap,
    swap_ms: ?u32 = null,
    settle_ms: ?u32 = null,
    show: ?ScrollEdge = null,
    scroll: ?ScrollEdge = null,
    transition: bool = false,
    ignore_title: bool = false,
    focus_scroll: ?bool = null,

    /// `style` and modifiers joined by spaces, as `hx-swap` and `HX-Reswap` read them.
    pub fn token(self: SwapSpec, a: Allocator) Allocator.Error![]const u8 {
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
};

/// `hx-get`: the URL to request with GET.
pub const hxGet = verb("hx-get");
/// `hx-post`: the URL to request with POST.
pub const hxPost = verb("hx-post");
/// `hx-put`: the URL to request with PUT.
pub const hxPut = verb("hx-put");
/// `hx-patch`: the URL to request with PATCH.
pub const hxPatch = verb("hx-patch");
/// `hx-delete`: the URL to request with DELETE.
pub const hxDelete = verb("hx-delete");
/// `hx-target`: the selector of the element the response goes to.
pub const hxTarget = verb("hx-target");
/// `hx-trigger`: the events that start the request.
pub const hxTrigger = verb("hx-trigger");
/// `hx-select`: the selector of the part of the response to use.
pub const hxSelect = verb("hx-select");
/// `hx-indicator`: the selector of what is shown while the request runs.
pub const hxIndicator = verb("hx-indicator");
/// `hx-push-url`: `true`, `false` or the URL to add to the history of the browser.
pub const hxPushUrl = verb("hx-push-url");
/// `hx-include`: the selector of other elements whose values go in the request.
pub const hxInclude = verb("hx-include");
/// `hx-boost`: `true` makes the links and forms inside navigate by AJAX.
pub const hxBoost = verb("hx-boost");
/// Text the user sees: take it from the translations.
pub const hxConfirm = verb("hx-confirm");
/// `hx-prompt`: a question asked before the request, whose answer goes in `HX-Prompt`. The user sees it too.
pub const hxPrompt = verb("hx-prompt");

/// `hx-preserve`: the element, which needs an `id`, stays as it is through the swaps.
pub const hxPreserve = html.flag("hx-preserve");
/// `hx-disable`: htmx ignores the element and what is inside it.
pub const hxDisable = html.flag("hx-disable");
/// `hx-history-elt`: the element saved and restored when going through the history, instead of the body.
pub const hxHistoryElt = html.flag("hx-history-elt");
/// `hx-validate`: the element is validated before it makes a request.
pub const hxValidate = html.attr("hx-validate", "true");
/// `hx-history="false"`: the page is not kept in the history cache of htmx.
pub const hxHistoryOff = html.attr("hx-history", "false");

fn verb(comptime attribute_name: []const u8) *const fn ([]const u8) Attribute {
    return struct {
        fn make(text: []const u8) Attribute {
            return html.attr(attribute_name, text);
        }
    }.make;
}

pub fn hxSwap(style: HxSwap) Attribute {
    return html.attr("hx-swap", style.token());
}

pub fn hxSwapSpec(b: *Builder, spec: SwapSpec) Attribute {
    const text = spec.token(b.allocator) catch return failed(b);
    return html.attr("hx-swap", text);
}

/// `hx-swap-oob`: `<style>:<selector>`.
pub fn hxSwapOob(b: *Builder, style: HxSwap, selector: []const u8) Attribute {
    return html.attr("hx-swap-oob", b.concat(b.concat(style.token(), ":"), selector));
}

/// `hx-sync`: `<selector>:<strategy>`.
pub fn hxSync(b: *Builder, selector: []const u8, strategy: HxSync) Attribute {
    return html.attr("hx-sync", b.concat(b.concat(selector, ":"), strategy.token()));
}

/// `hx-on:<event>`; `htmx_event` makes it `hx-on::<event>` (the `htmx:` events). The name is checked as any attribute.
pub fn hxOn(b: *Builder, event: []const u8, script: []const u8, htmx_event: bool) Attribute {
    const prefix = if (htmx_event) "hx-on::" else "hx-on:";
    return b.dynamicAttr(b.concat(prefix, event), script);
}

/// `hx-vals` or `hx-headers` content: `value` as JSON.
pub fn hxVals(b: *Builder, values: anytype) Attribute {
    const text = json.write(b.allocator, values, false) catch return failed(b);
    return html.attr("hx-vals", text);
}

pub fn hxHeaders(b: *Builder, values: anytype) Attribute {
    const text = json.write(b.allocator, values, false) catch return failed(b);
    return html.attr("hx-headers", text);
}

/// `hx-params`: `*` (all), `none`, a list, or `not a,b`.
pub fn hxParams(text: []const u8) Attribute {
    return html.attr("hx-params", text);
}

fn failed(b: *Builder) Attribute {
    b.record(error.OutOfMemory);
    return .{ .name = "hx-vals", .value = "" };
}

/// A header of a request or a response; it does not copy its texts.
pub const Header = struct { name: []const u8, value: []const u8 };

/// The names of the headers htmx sends, which `Request` reads.
pub const request_headers = struct {
    pub const request = "HX-Request";
    pub const boosted = "HX-Boosted";
    pub const target = "HX-Target";
    pub const trigger = "HX-Trigger";
    pub const trigger_name = "HX-Trigger-Name";
    pub const current_url = "HX-Current-URL";
    pub const prompt = "HX-Prompt";
    pub const history_restore = "HX-History-Restore-Request";
};

/// `Vary` of a response that changes with the htmx request headers.
pub const vary = "HX-Request, HX-Boosted, HX-History-Restore-Request";

/// The htmx headers of a request. They come from the client: never use them to authorize.
pub const Request = struct {
    headers: []const Header,

    pub fn isHtmx(self: Request) bool {
        return self.flag(request_headers.request);
    }

    pub fn boosted(self: Request) bool {
        return self.flag(request_headers.boosted);
    }

    pub fn historyRestore(self: Request) bool {
        return self.flag(request_headers.history_restore);
    }

    /// htmx asks for a part of the page (not boosted, not a history restore).
    pub fn fragment(self: Request) bool {
        return self.isHtmx() and !self.boosted() and !self.historyRestore();
    }

    /// An `hx-boost` navigation: the content goes back, the shell stays.
    pub fn navigation(self: Request) bool {
        return self.boosted() and !self.historyRestore();
    }

    pub fn target(self: Request) ?[]const u8 {
        return self.header(request_headers.target);
    }

    pub fn trigger(self: Request) ?[]const u8 {
        return self.header(request_headers.trigger);
    }

    pub fn triggerName(self: Request) ?[]const u8 {
        return self.header(request_headers.trigger_name);
    }

    pub fn currentUrl(self: Request) ?[]const u8 {
        return self.header(request_headers.current_url);
    }

    pub fn prompt(self: Request) ?[]const u8 {
        return self.header(request_headers.prompt);
    }

    /// A header by name, case-insensitive.
    pub fn header(self: Request, header_name: []const u8) ?[]const u8 {
        for (self.headers) |candidate| {
            if (std.ascii.eqlIgnoreCase(candidate.name, header_name)) return candidate.value;
        }
        return null;
    }

    /// The header is exactly `true`.
    fn flag(self: Request, header_name: []const u8) bool {
        const found = self.header(header_name) orelse return false;
        return std.mem.eql(u8, found, "true");
    }
};

/// `InvalidValue`: a header value with a line break. The others come from writing the detail of an event.
pub const ResponseError = events_api.Error || error{InvalidValue};

/// An event the response fires in the client; a null `detail` is an event without one.
const Event = struct { name: []const u8, detail: ?tree.Value };

/// The `HX-*` headers of a response, built up and then read with `finish`. A value with a line break is refused
/// (`error.InvalidValue`): it would split the header.
pub const Response = struct {
    a: Allocator,
    headers: std.ArrayList(Header) = .empty,
    triggers: std.ArrayList(Event) = .empty,
    after_swap: std.ArrayList(Event) = .empty,
    after_settle: std.ArrayList(Event) = .empty,

    pub fn init(a: Allocator) Response {
        return .{ .a = a };
    }

    /// A full navigation.
    pub fn redirect(self: *Response, url: []const u8) ResponseError!void {
        try self.set("HX-Redirect", url);
    }

    /// An AJAX navigation, no reload.
    pub fn location(self: *Response, url: []const u8) ResponseError!void {
        try self.set("HX-Location", url);
    }

    pub fn refresh(self: *Response) ResponseError!void {
        try self.set("HX-Refresh", "true");
    }

    pub fn retarget(self: *Response, selector: []const u8) ResponseError!void {
        try self.set("HX-Retarget", selector);
    }

    pub fn reselect(self: *Response, selector: []const u8) ResponseError!void {
        try self.set("HX-Reselect", selector);
    }

    pub fn reswap(self: *Response, spec: SwapSpec) ResponseError!void {
        try self.set("HX-Reswap", try spec.token(self.a));
    }

    pub fn pushUrl(self: *Response, url: []const u8) ResponseError!void {
        try self.set("HX-Push-Url", url);
    }

    pub fn replaceUrl(self: *Response, url: []const u8) ResponseError!void {
        try self.set("HX-Replace-Url", url);
    }

    pub fn noPushUrl(self: *Response) ResponseError!void {
        try self.set("HX-Push-Url", "false");
    }

    pub fn noReplaceUrl(self: *Response) ResponseError!void {
        try self.set("HX-Replace-Url", "false");
    }

    /// An event for the client, with no detail.
    pub fn trigger(self: *Response, event: []const u8) ResponseError!void {
        try self.triggers.append(self.a, .{ .name = event, .detail = null });
    }

    /// An event with a detail: any value `pipeline.emitValue` takes.
    pub fn triggerWith(self: *Response, event: []const u8, detail: anytype) ResponseError!void {
        const value = try pipeline.build(self.a, pipeline.valueOf(detail), .replace);
        try self.triggers.append(self.a, .{ .name = event, .detail = value });
    }

    pub fn triggerAfterSwap(self: *Response, event: []const u8) ResponseError!void {
        try self.after_swap.append(self.a, .{ .name = event, .detail = null });
    }

    pub fn triggerAfterSettle(self: *Response, event: []const u8) ResponseError!void {
        try self.after_settle.append(self.a, .{ .name = event, .detail = null });
    }

    /// Every header written so far, with the `HX-Trigger*` ones made from the events.
    pub fn finish(self: *Response) ResponseError![]const Header {
        try self.events("HX-Trigger", self.triggers.items);
        try self.events("HX-Trigger-After-Swap", self.after_swap.items);
        try self.events("HX-Trigger-After-Settle", self.after_settle.items);
        return self.headers.items;
    }

    fn set(self: *Response, header_name: []const u8, text: []const u8) ResponseError!void {
        if (std.mem.indexOfAny(u8, text, "\r\n") != null) return error.InvalidValue;
        for (self.headers.items) |*existing| {
            if (!std.mem.eql(u8, existing.name, header_name)) continue;
            existing.value = text;
            return;
        }
        try self.headers.append(self.a, .{ .name = header_name, .value = text });
    }

    /// Names only: `a, b`. Any detail: a JSON object of event to detail (`""` for one without).
    fn events(self: *Response, header_name: []const u8, list: []const Event) ResponseError!void {
        if (list.len == 0) return;
        var printer = json.Printer.init(self.a, false);
        const p = printer.processor();
        var names: std.ArrayList([]const u8) = .empty;
        var detailed = false;
        try p.startMap();
        for (list) |event| {
            try names.append(self.a, event.name);
            try p.key(event.name);
            if (event.detail) |detail| try pipeline.emitTree(p, detail) else try p.scalar(.{ .string = "" });
            detailed = detailed or event.detail != null;
        }
        try p.endMap();
        try self.set(header_name, if (detailed) try printer.text() else try std.mem.join(self.a, ", ", names.items));
    }
};
