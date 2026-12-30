//! Reads the headers htmx sends: the methods of `Request`.
const std = @import("std");

const types = @import("lang/htmx/types.zig");
const Request = types.Request;
const names = types.request_headers;

pub fn isHtmx(self: Request) bool {
    return flag(self, names.request);
}

pub fn boosted(self: Request) bool {
    return flag(self, names.boosted);
}

pub fn historyRestore(self: Request) bool {
    return flag(self, names.history_restore);
}

/// htmx asks for a part of the page (not boosted, not a history restore).
pub fn fragment(self: Request) bool {
    return self.isHtmx() and !self.boosted() and !self.historyRestore();
}

/// An `hx-boost` navigation: the content goes back, the shell stays.
pub fn navigation(self: Request) bool {
    return self.boosted() and !self.historyRestore();
}

pub fn target(self: Request) ?[]const u8 {
    return self.header(names.target);
}

pub fn trigger(self: Request) ?[]const u8 {
    return self.header(names.trigger);
}

pub fn triggerName(self: Request) ?[]const u8 {
    return self.header(names.trigger_name);
}

pub fn currentUrl(self: Request) ?[]const u8 {
    return self.header(names.current_url);
}

pub fn prompt(self: Request) ?[]const u8 {
    return self.header(names.prompt);
}

/// A header by name, case-insensitive.
pub fn header(self: Request, header_name: []const u8) ?[]const u8 {
    for (self.headers) |candidate| {
        if (std.ascii.eqlIgnoreCase(candidate.name, header_name)) return candidate.value;
    }
    return null;
}

/// The header is exactly `true`.
fn flag(self: Request, header_name: []const u8) bool {
    const found = self.header(header_name) orelse return false;
    return std.mem.eql(u8, found, "true");
}
