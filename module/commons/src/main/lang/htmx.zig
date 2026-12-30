//! htmx: the `hx-*` attributes next to the HTML DSL, and reading and writing the `HX-*` headers. Reference: https://htmx.org/reference/
//!
//! Attribute names keep the prefix (`hx-get` is `hxGet`). A function that has to build text takes the HTML `Builder`, whose
//! memory it uses. `hxOn` takes JavaScript: never concatenate user data into it.
//!
//! This file is the public API; the files of `lang/htmx/` are private.
const html = @import("lang/html.zig");
const attributes = @import("lang/htmx/attributes.zig");
const types = @import("lang/htmx/types.zig");
pub const Header = types.Header;
pub const HxSwap = types.HxSwap;
pub const HxSync = types.HxSync;
pub const Request = types.Request;
pub const Response = types.Response;
pub const ResponseError = types.ResponseError;
pub const ScrollEdge = types.ScrollEdge;
pub const SwapSpec = types.SwapSpec;
pub const request_headers = types.request_headers;
pub const vary = types.vary;

/// `hx-get`: the URL to request with GET.
pub const hxGet = attributes.verb("hx-get");
/// `hx-post`: the URL to request with POST.
pub const hxPost = attributes.verb("hx-post");
/// `hx-put`: the URL to request with PUT.
pub const hxPut = attributes.verb("hx-put");
/// `hx-patch`: the URL to request with PATCH.
pub const hxPatch = attributes.verb("hx-patch");
/// `hx-delete`: the URL to request with DELETE.
pub const hxDelete = attributes.verb("hx-delete");
/// `hx-target`: the selector of the element the response goes to.
pub const hxTarget = attributes.verb("hx-target");
/// `hx-trigger`: the events that start the request.
pub const hxTrigger = attributes.verb("hx-trigger");
/// `hx-select`: the selector of the part of the response to use.
pub const hxSelect = attributes.verb("hx-select");
/// `hx-indicator`: the selector of what is shown while the request runs.
pub const hxIndicator = attributes.verb("hx-indicator");
/// `hx-push-url`: `true`, `false` or the URL to add to the history of the browser.
pub const hxPushUrl = attributes.verb("hx-push-url");
/// `hx-include`: the selector of other elements whose values go in the request.
pub const hxInclude = attributes.verb("hx-include");
/// `hx-boost`: `true` makes the links and forms inside navigate by AJAX.
pub const hxBoost = attributes.verb("hx-boost");
/// Text the user sees: take it from the translations.
pub const hxConfirm = attributes.verb("hx-confirm");
/// `hx-prompt`: a question asked before the request, whose answer goes in `HX-Prompt`. The user sees it too.
pub const hxPrompt = attributes.verb("hx-prompt");
/// `hx-params`: `*` (all), `none`, a list, or `not a,b`.
pub const hxParams = attributes.verb("hx-params");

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

/// `hx-swap`: how the response enters the page.
pub const hxSwap = attributes.hxSwap;
/// `hx-swap` with modifiers.
pub const hxSwapSpec = attributes.hxSwapSpec;
/// `hx-swap-oob`: `<style>:<selector>`.
pub const hxSwapOob = attributes.hxSwapOob;
/// `hx-sync`: `<selector>:<strategy>`.
pub const hxSync = attributes.hxSync;
/// `hx-on:<event>`, or `hx-on::<event>` for the `htmx:` events.
pub const hxOn = attributes.hxOn;
/// `hx-vals`: the value given, as JSON.
pub const hxVals = attributes.hxVals;
/// `hx-headers`: the value given, as JSON.
pub const hxHeaders = attributes.hxHeaders;
