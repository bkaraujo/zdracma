//! Configuração, in two tabs: Geral and Sobre (`about.zig`). Geral has the notices (toasts) of what was done, where on
//! the window they show, how long each stays and how many show at once; and the display: how fast the wheel scrolls
//! and the fonts of the side bar and of the screens, which Control and the wheel also change, at once (`step`). Kept in
//! `settings.txt`, beside the book, and, with a session, with the account of the user (`shell/account.zig`); saving shows
//! a notice, already as it was set.
//!
//! The interface of `screens/form/preferences/`, read as `screens.preferences`.
const preferences = @import("infrastructure/ui/screens/form/preferences/preferences.zig");
pub const places = preferences.places;
pub const saved = preferences.saved;
pub const tabs = preferences.tabs;
const types = @import("infrastructure/ui/screens/form/preferences/types.zig");
pub const Folder = types.Folder;
pub const Frame = types.Frame;
pub const Names = types.Names;
pub const Preferences = types.Preferences;
