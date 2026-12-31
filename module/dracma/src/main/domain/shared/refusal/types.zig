//! The types of `shared/refusal`. The functions are in `refusal.zig`; a type names the ones that are its methods.
const Money = @import("commons/money.zig").Money;
const ids = @import("domain/shared/id.zig");
const refusals = @import("domain/shared/refusal/refusal.zig");

/// `BusinessError.Validation`, `BusinessRule` and `NotFound` of the Java.
pub const Kind = enum { validation, rule, not_found };

/// `text` borrows from the state or from the spec: valid until the next change of the ledger.
pub const Param = union(enum) { text: []const u8, plain: u32, code: u32, money: Money, id: ids.Id };

/// Why something was refused: the key of its message and up to two parameters of it. It owns no text (`copied`).
pub const Refusal = struct {
    kind: Kind,
    key: []const u8,
    names: [2][]const u8 = .{ "", "" },
    params: [2]Param = undefined,
    count: u2 = 0,
    /// Position of the refused leg or line.
    leg: ?u16 = null,

    pub const validation = refusals.validation;
    pub const rule = refusals.rule;
    pub const notFound = refusals.notFound;
    pub const with = refusals.with;
    pub const at = refusals.at;
    pub const copied = refusals.copied;
    pub const render = refusals.render;
    pub const value = refusals.value;
};

/// What a use case answers: the result, or why it refused.
pub fn Outcome(comptime T: type) type {
    return union(enum) { done: T, refused: Refusal };
}
