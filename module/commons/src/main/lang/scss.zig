//! SCSS and Sass (the indented syntax) over CSS: a sheet written in them becomes CSS, which is all the rest of the
//! code reads (`lang/css.zig`, the browser).
//!
//! `Sheets` is a decorator of the place the sheets come from: asked for `app.css`, it answers that file or, when there
//! is none, the CSS of `app.scss` or `app.sass`. Who asks doesn't know which.
//!
//! What there is: variables (`!default`, `!global`), nesting with `&`, `#{}`, `@use` (of sheets, and `sass:math`,
//! `color`, `list`, `map`, `string`), `@mixin`, `@include`, `@content`, `@function`, `@if`, `@else`, `@each`, `@for`,
//! arithmetic, lists and maps, `//`. Refused with `error.Unsupported`: `@extend` and placeholders, `@forward`,
//! `@while`, `@at-root`, `@import` of sheets, `with (…)`, `$rest...`, nested properties. Comments don't go to the CSS.
//! A function that is not here is taken as one of CSS and goes to it as written.
//!
//! This file is the public API, of SCSS and of Sass; the files of `lang/scss/` are private.
const sheets = @import("lang/scss/sheets.zig");
/// The CSS of a sheet, from its name and text; the ones it uses come from a `Source`. The memory is an arena. On an
/// error, the `Position` given is where.
pub const compile = sheets.compile;
/// Whether a name is of a sheet to compile: not CSS, nor one only others use (`_name.scss`).
pub const compiles = sheets.compiles;
const types = @import("lang/scss/types.zig");
pub const Error = types.Error;
pub const Position = types.Position;
pub const Sheets = types.Sheets;
pub const Source = types.Source;
