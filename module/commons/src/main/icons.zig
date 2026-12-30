//! The icons of Font Awesome Free (https://fontawesome.com), version `version`: `find` gives one by its name, as the path
//! data of its SVG, and `outline` turns that into the quadratic contours of a glyph.
//! The license is `icons/catalog/LICENSE.txt`: the icons are CC BY 4.0, and whoever shows them gives `attribution`.
//!
//! This file is the public API; the files of `icons/`, a directory for each part, are private, and the build refuses them to
//! the rest of the code (`layer`).
const catalog = @import("icons/catalog/catalog.zig");
pub const count = catalog.count;
pub const find = catalog.find;
pub const iterator = catalog.iterator;
const catalogs = @import("icons/catalog/types.zig");
pub const Icon = catalogs.Icon;
pub const Iterator = catalogs.Iterator;
pub const Style = catalogs.Style;
pub const attribution = catalogs.attribution;
pub const version = catalogs.version;
const outlining = @import("icons/outline/outline.zig");
pub const outline = outlining.outline;
const outlines = @import("icons/outline/types.zig");
pub const Outline = outlines.Outline;
pub const OutlineError = outlines.OutlineError;
pub const Point = outlines.Point;
pub const units_per_em = outlines.units_per_em;
