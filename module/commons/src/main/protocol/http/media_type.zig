//! MIME types, with the `Content-Type` value each one is sent with.

const std = @import("std");

/// The types this layer knows; any other `Content-Type` parses to null.
pub const MediaType = enum {
    text_plain,
    text_html,
    text_css,
    text_event_stream,
    application_json,
    application_xml,
    application_form,
    application_octet_stream,
    application_protobuf,
    multipart_form_data,

    /// The bare MIME type.
    pub fn value(self: MediaType) []const u8 {
        return switch (self) {
            .text_plain => "text/plain",
            .text_html => "text/html",
            .text_css => "text/css",
            .text_event_stream => "text/event-stream",
            .application_json => "application/json",
            .application_xml => "application/xml",
            .application_form => "application/x-www-form-urlencoded",
            .application_octet_stream => "application/octet-stream",
            .application_protobuf => "application/x-protobuf",
            .multipart_form_data => "multipart/form-data",
        };
    }

    /// Text types carry `charset=UTF-8`; binary and multipart do not.
    pub fn contentType(self: MediaType) []const u8 {
        return switch (self) {
            .text_plain => "text/plain; charset=UTF-8",
            .text_html => "text/html; charset=UTF-8",
            .text_css => "text/css; charset=UTF-8",
            .text_event_stream => "text/event-stream; charset=UTF-8",
            .application_json => "application/json; charset=UTF-8",
            .application_xml => "application/xml; charset=UTF-8",
            .application_form, .application_octet_stream, .application_protobuf, .multipart_form_data => self.value(),
        };
    }

    /// The type of a `Content-Type` header, parameters ignored and case folded; null when unknown.
    pub fn fromContentType(header: []const u8) ?MediaType {
        const end = std.mem.findScalar(u8, header, ';') orelse header.len;
        const bare = std.mem.trim(u8, header[0..end], " \t");
        for (std.enums.values(MediaType)) |candidate| {
            if (std.ascii.eqlIgnoreCase(bare, candidate.value())) return candidate;
        }
        return null;
    }
};
