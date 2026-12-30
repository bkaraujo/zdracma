//! Routes and JSON over `protocol/http.zig`: the `Router` and the `Dispatcher` that puts it at the end of the HTTP chain, what
//! a handler receives (`WebRequest`) and answers (`ok`, `created`, `Problem`), and the filters, in the namespace `filter`:
//! `filter.StaticFiles` and `filter.RequestLogger`. See `web/AGENTS.md` for how they are used.
//!
//! This file is the public API; the files of `web/`, a directory for each part, are private, and the build refuses them to
//! the rest of the code (`layer`).
pub const filter = @import("web/filter.zig");
const reply = @import("web/reply/reply.zig");
pub const created = reply.created;
pub const ok = reply.ok;
pub const send = reply.send;
const replies = @import("web/reply/types.zig");
pub const Problem = replies.Problem;
const template = @import("web/routing/template.zig");
pub const capture = template.capture;
const routing = @import("web/routing/types.zig");
pub const Dispatcher = routing.Dispatcher;
pub const Found = routing.Found;
pub const Handler = routing.Handler;
pub const Match = routing.Match;
pub const RegisterError = routing.RegisterError;
pub const Route = routing.Route;
pub const Router = routing.Router;
pub const TemplateError = routing.TemplateError;
pub const WebRequest = routing.WebRequest;
