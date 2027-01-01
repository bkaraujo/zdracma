//! A report a screen draws, kept between frames: each event (a move of the pointer) draws a frame, and the report reads
//! the ledger. In the client mode it is asked of the server, which computes it, and in the standalone mode of the facade
//! that reads its part of the database (`local_report_facade.zig`), both on the queue of the reads: the screen draws
//! what came or that it is on its way. The book of this device is computed here. It is asked or computed again only
//! when what it depends on changes: the ledger read (never told by its address, which another ledger takes), its
//! version, what is asked and, where it is asked of a facade, the screen being opened again.
//!
//! The interface of `screens/form/reported/`, read as `screens.reported`.
const reported = @import("infrastructure/ui/screens/form/reported/reported.zig");
pub const placeholder = reported.placeholder;
const types = @import("infrastructure/ui/screens/form/reported/types.zig");
pub const Found = types.Found;
pub const Reported = types.Reported;
pub const Source = types.Source;
