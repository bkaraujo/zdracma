//! The type of `i18n/locale`. The functions are in `locale.zig`; the type names the one that is its method.
const locales = @import("i18n/locale/locale.zig");

/// A language with a message file, which has its name (`pt_BR.properties`).
pub const Locale = enum {
    pt_BR,
    en_US,

    /// The one used when none is asked for, or none asked for is spoken.
    pub const default: Locale = .pt_BR;

    pub const from = locales.from;
};
