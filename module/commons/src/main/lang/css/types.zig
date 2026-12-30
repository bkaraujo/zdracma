//! The types of `lang/css`. The functions are in the other files of the directory; a type names the ones that are its
//! methods, so that `declarations.next()` reaches `rules.zig`.
const rules = @import("lang/css/rules.zig");

/// Why a style sheet, or one of its values, can't be read.
pub const Error = error{
    /// A comment, a quoted text or a rule is not closed.
    Syntax,
    /// The value is not of the kind asked.
    InvalidValue,
};

/// A color, 8 bits a channel; `a` is 255 when opaque.
pub const Rgba = struct { r: u8, g: u8, b: u8, a: u8 = 255 };

/// One declaration of a rule: `name` with its dashes, `value` without the spaces around it.
pub const Declaration = struct { name: []const u8, value: []const u8 };

/// The declarations of the body of a rule, in order.
pub const Declarations = struct {
    body: []const u8,
    at: usize = 0,

    pub const next = rules.next;
};
