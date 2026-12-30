//! Internationalization: the visible text is out of the code, one file of `key=value` lines per language, with
//! named placeholders (`{name}`). The `format.*` keys say how the language writes money and dates: the functions of the
//! namespace `format`. The files are outside the binary. Both languages must have the same keys, each with the same
//! placeholders: `check` enforces it on build and `Catalog.load` on reading.
//!
//! This file is the public API; the files of `i18n/`, a directory for each part, are private, and the build refuses them to
//! the rest of the code (`layer`).
const catalogs = @import("i18n/catalog/types.zig");
pub const Catalog = catalogs.Catalog;
pub const format = @import("i18n/format.zig");
const locales = @import("i18n/locale/types.zig");
pub const Locale = locales.Locale;
const comparison = @import("i18n/message/comparison.zig");
pub const check = comparison.check;
const entries = @import("i18n/message/entries.zig");
pub const pairs = entries.pairs;
pub const term = entries.term;
const template = @import("i18n/message/template.zig");
pub const fill = template.fill;
const messages = @import("i18n/message/types.zig");
pub const Arg = messages.Arg;
pub const Pair = messages.Pair;
pub const Value = messages.Value;
