//! `GtkLabel` of GTK 4. The text is copied by GTK.

pub const Label = opaque {};

/// `PangoWrapMode`.
pub const WrapMode = enum(c_int) { word, char, word_char };
/// `PangoEllipsizeMode`.
pub const EllipsizeMode = enum(c_int) { none, start, middle, end };
pub const Justification = enum(c_int) { left, right, center, fill };

pub extern fn gtk_label_new(text: ?[*:0]const u8) *Label;
pub extern fn gtk_label_set_text(label: *Label, text: [*:0]const u8) void;
pub extern fn gtk_label_get_text(label: *Label) [*:0]const u8;
pub extern fn gtk_label_set_markup(label: *Label, markup: [*:0]const u8) void;
pub extern fn gtk_label_set_use_markup(label: *Label, setting: c_int) void;
pub extern fn gtk_label_set_xalign(label: *Label, xalign: f32) void;
pub extern fn gtk_label_set_yalign(label: *Label, yalign: f32) void;
pub extern fn gtk_label_set_justify(label: *Label, justification: Justification) void;
pub extern fn gtk_label_set_wrap(label: *Label, wrap: c_int) void;
pub extern fn gtk_label_set_wrap_mode(label: *Label, mode: WrapMode) void;
pub extern fn gtk_label_set_ellipsize(label: *Label, mode: EllipsizeMode) void;
pub extern fn gtk_label_set_selectable(label: *Label, setting: c_int) void;
pub extern fn gtk_label_set_width_chars(label: *Label, n_chars: c_int) void;
pub extern fn gtk_label_set_max_width_chars(label: *Label, n_chars: c_int) void;
pub extern fn gtk_label_set_lines(label: *Label, lines: c_int) void;
