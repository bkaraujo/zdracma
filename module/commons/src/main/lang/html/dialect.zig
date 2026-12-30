//! What changes between the versions of HTML: the methods of `Dialect`.
const types = @import("lang/html/types.zig");

/// `<meta>` that declares the charset.
pub fn metaCharset(self: types.Dialect, b: *types.Builder, charset: []const u8) types.Node {
    const attributes = @import("lang/html/attributes.zig");
    const attr = attributes.attr;
    return switch (self) {
        .html5 => b.meta(.{attr("charset", charset)}),
        .html4 => b.meta(.{ attr("http-equiv", "Content-Type"), attr("content", b.concat("text/html; charset=", charset)) }),
    };
}

pub fn doctype(self: types.Dialect) []const u8 {
    return switch (self) {
        .html5 => "<!DOCTYPE html>",
        .html4 => "<!DOCTYPE HTML PUBLIC \"-//W3C//DTD HTML 4.01//EN\" \"http://www.w3.org/TR/html4/strict.dtd\">",
    };
}
