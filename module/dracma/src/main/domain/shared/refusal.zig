//! A business error as a value: message key and parameters, never ready text.
const std = @import("std");

const i18n = @import("commons/i18n.zig");
const Money = @import("commons/money.zig").Money;
const ids = @import("domain/shared/id.zig");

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

    pub fn validation(key: []const u8) Refusal {
        return .{ .kind = .validation, .key = key };
    }

    pub fn rule(key: []const u8) Refusal {
        return .{ .kind = .rule, .key = key };
    }

    pub fn notFound(key: []const u8) Refusal {
        return .{ .kind = .not_found, .key = key };
    }

    /// The refusal with one more parameter.
    pub fn with(self: Refusal, name: []const u8, param: Param) Refusal {
        var result = self;
        result.names[result.count] = name;
        result.params[result.count] = param;
        result.count += 1;
        return result;
    }

    pub fn at(self: Refusal, leg: usize) Refusal {
        var result = self;
        result.leg = @intCast(leg);
        return result;
    }

    /// The refusal with its texts copied, to outlive what they borrow from.
    pub fn copied(self: Refusal, a: std.mem.Allocator) std.mem.Allocator.Error!Refusal {
        var result = self;
        for (result.params[0..result.count]) |*param| {
            if (param.* == .text) param.* = .{ .text = try a.dupe(u8, param.text) };
        }
        return result;
    }

    pub fn render(self: Refusal, w: *std.Io.Writer, catalog: i18n.Catalog, locale: i18n.Locale) std.Io.Writer.Error!void {
        var args: [2]i18n.Arg = undefined;
        var texts: [2][36]u8 = undefined;
        for (self.names[0..self.count], self.params[0..self.count], 0..) |name, param, i| {
            args[i] = .{ .name = name, .value = value(param, &texts[i]) };
        }
        try catalog.write(w, locale, self.key, args[0..self.count]);
    }

    /// The value of `param` for the catalog; an id is written in `buffer`.
    pub fn value(param: Param, buffer: *[36]u8) i18n.Value {
        return switch (param) {
            .text => |text| .{ .text = text },
            .plain => |number| .{ .plain = number },
            .code => |number| .{ .code = number },
            .money => |amount| .{ .money = amount },
            .id => |id| .{ .text = ids.text(id, buffer) },
        };
    }
};

/// What a use case answers: the result, or why it refused.
pub fn Outcome(comptime T: type) type {
    return union(enum) { done: T, refused: Refusal };
}
