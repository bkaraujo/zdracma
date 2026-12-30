//! CSS: reads the custom properties (`--name: value`) of a style sheet, so that the look a page takes from it also
//! serves code in Zig. `rule` and `Declarations` read at run time or while compiling, without allocating; `properties`
//! fills a struct while compiling, and a property missing or that can't be read is a compile error.
//!
//! What is read: the rules of the top level, comments, quoted text, colors (`#RGB`, `#RRGGBB`, `#RRGGBBAA`) and whole
//! numbers of pixels (`12px`, `0`). Not read: `var()`, `calc()`, other units, and rules inside others (`@media`).
//!
//! This file is the public API; the files of `lang/css/` are private.
/// A struct with each field filled, while compiling, by the property of its name in a rule.
pub const properties = @import("lang/css/properties.zig").properties;
const rules = @import("lang/css/rules.zig");
/// The value of a property in the body of a rule: the last one, as in CSS; null when there is none.
pub const property = rules.property;
/// The body of the first rule of the top level whose selector is exactly the one given; null when there is none.
pub const rule = rules.rule;
const types = @import("lang/css/types.zig");
pub const Declaration = types.Declaration;
pub const Declarations = types.Declarations;
pub const Error = types.Error;
pub const Rgba = types.Rgba;
const values = @import("lang/css/values.zig");
/// `#RGB`, `#RRGGBB` or `#RRGGBBAA`.
pub const color = values.color;
/// A whole number of pixels: `12px`, or `0`, which needs no unit.
pub const pixels = values.pixels;
