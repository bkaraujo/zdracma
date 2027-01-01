//! The types of `screens/admin/signup`. The functions are in the other files of the directory; a type names the ones
//! that are its methods.
const gates = @import("infrastructure/ui/screens/access/gate.zig");
const signups = @import("infrastructure/ui/screens/admin/signup/signup.zig");
const editors = @import("infrastructure/ui/widgets.zig").editor;
const toasts = @import("infrastructure/ui/widgets.zig").toast;

/// What the card keeps between frames: the CPF as typed, what was refused and the last code.
pub const Signup = struct {
    login: editors.Editor,
    said: toasts.Note = .{},
    /// The code generated and for whom: kept on the screen until another, or until the mode ends.
    code: gates.Kept(16) = .{},
    note: gates.Kept(128) = .{},

    pub const init = signups.init;
    pub const deinit = signups.deinit;
    pub const clear = signups.clear;
};
