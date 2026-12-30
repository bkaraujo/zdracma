//! The type of `i18n/catalog`. The functions are in `catalog.zig`; the type names the ones that are its methods.
const catalogs = @import("i18n/catalog/catalog.zig");

/// The messages, read at run time from `pt_BR.properties` and `en_US.properties` of a directory.
pub const Catalog = struct {
    pt_br: []const u8,
    en_us: []const u8,

    pub const load = catalogs.load;
    pub const deinit = catalogs.deinit;
    pub const file = catalogs.file;
    pub const template = catalogs.template;
    pub const write = catalogs.write;
};
