//! The methods of `Forms`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("infrastructure/ui/screens/access/gate/types.zig");
const Forms = types.Forms;

pub fn init(gpa: Allocator) Forms {
    var forms: Forms = undefined;
    inline for (@typeInfo(Forms).@"struct".field_names) |name| @field(forms, name) = .init(gpa);

    const access = @import("application/access.zig");
    forms.ledger.limit = access.ledger_name_max * 4;
    return forms;
}

pub fn deinit(self: *Forms) void {
    inline for (@typeInfo(Forms).@"struct".field_names) |name| @field(self, name).deinit();
}

pub fn empty(self: *Forms) void {
    inline for (@typeInfo(Forms).@"struct".field_names) |name| @field(self, name).clear();
}

/// No password stays in memory once it was sent.
pub fn forget(self: *Forms) void {
    self.password.clear();
    self.new_password.clear();
    self.repeat.clear();
}
