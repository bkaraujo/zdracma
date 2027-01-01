//! What the screens open show of the ledger, shared by the two connections of the client mode: the reports note here what
//! they ask for (`remote_report_facade.zig`), a change names it to the server (`remote_ledger_store.zig`), which answers
//! it worked out again with the change in it, and the reports take that instead of asking. Each answer is taken once, and
//! only by a report already on the screen: a screen opened again always asks the server.
//!
//! The interface of `client/screen_views/`, for the rest of `client/` and for `client.zig`, which gives it out.
const screen_views = @import("infrastructure/http/client/screen_views/screen_views.zig");
pub const field_max = screen_views.field_max;
const types = @import("infrastructure/http/client/screen_views/types.zig");
pub const ScreenViews = types.ScreenViews;
