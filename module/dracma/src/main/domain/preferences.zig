//! The preferences of the screens: of the user, not of a ledger. The device keeps them too, for before Entrar.
//!
//! The public API of `preferences`: the files of `preferences/` are private, and the build refuses them to the rest of the
//! code (`layer`).
const settings = @import("domain/preferences/settings.zig");
pub const checked = settings.checked;
pub const get = settings.get;
pub const set = settings.set;
const types = @import("domain/preferences/types.zig");
pub const Named = types.Named;
pub const Scheme = types.Scheme;
pub const Setting = types.Setting;
pub const Settings = types.Settings;
pub const scheme_name = types.scheme_name;
