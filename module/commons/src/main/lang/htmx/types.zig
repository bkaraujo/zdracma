//! The types of `lang/htmx`, with the names of its headers. The functions are in the other files of the directory; a type
//! names the ones that are its methods, so that `response.finish()` reaches `response.zig`.
const std = @import("std");

const requests = @import("lang/htmx/request.zig");
const responses = @import("lang/htmx/response.zig");
const tokens = @import("lang/htmx/tokens.zig");
const processor = @import("serializer/processor.zig");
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

    pub const token = tokens.ofSwap;
};

/// The edge that the `show` and `scroll` modifiers of a swap bring into view.
pub const ScrollEdge = enum {
    top,
    bottom,

    pub const token = tokens.ofEdge;
};

/// `hx-sync` strategies.
pub const HxSync = enum {
    drop,
    abort,
    replace,
    queue_first,
    queue_last,
    queue_all,

    pub const token = tokens.ofSync;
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

    pub const token = tokens.ofSpec;
};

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

    pub const isHtmx = requests.isHtmx;
    pub const boosted = requests.boosted;
    pub const historyRestore = requests.historyRestore;
    pub const fragment = requests.fragment;
    pub const navigation = requests.navigation;
    pub const target = requests.target;
    pub const trigger = requests.trigger;
    pub const triggerName = requests.triggerName;
    pub const currentUrl = requests.currentUrl;
    pub const prompt = requests.prompt;
    pub const header = requests.header;
};

/// `InvalidValue`: a header value with a line break. The others come from writing the detail of an event.
pub const ResponseError = processor.Error || error{InvalidValue};

/// An event the response fires in the client; a null `detail` is an event without one.
pub const Event = struct { name: []const u8, detail: ?tree.Value };

/// The `HX-*` headers of a response, built up and then read with `finish`. A value with a line break is refused
/// (`error.InvalidValue`): it would split the header.
pub const Response = struct {
    a: std.mem.Allocator,
    headers: std.ArrayList(Header) = .empty,
    triggers: std.ArrayList(Event) = .empty,
    after_swap: std.ArrayList(Event) = .empty,
    after_settle: std.ArrayList(Event) = .empty,

    pub const init = responses.init;
    pub const redirect = responses.redirect;
    pub const location = responses.location;
    pub const refresh = responses.refresh;
    pub const retarget = responses.retarget;
    pub const reselect = responses.reselect;
    pub const reswap = responses.reswap;
    pub const pushUrl = responses.pushUrl;
    pub const replaceUrl = responses.replaceUrl;
    pub const noPushUrl = responses.noPushUrl;
    pub const noReplaceUrl = responses.noReplaceUrl;
    pub const trigger = responses.trigger;
    pub const triggerWith = responses.triggerWith;
    pub const triggerAfterSwap = responses.triggerAfterSwap;
    pub const triggerAfterSettle = responses.triggerAfterSettle;
    pub const finish = responses.finish;
};
