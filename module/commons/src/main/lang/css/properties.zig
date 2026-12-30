//! Fills a struct with the custom properties of a rule, while compiling.
const std = @import("std");

/// `T` with each field filled by the property of its name in the rule `selector`: `prefix` and the name, `_` as `-`
/// (`on_primary` is `--on-primary`; with the prefix `space-`, `small` is `--space-small`). A struct with the fields
/// `r`, `g`, `b` and `a` is a color; an integer, pixels.
pub fn properties(comptime T: type, comptime sheet: []const u8, comptime selector: []const u8, comptime prefix: []const u8) T {
    const rules = @import("lang/css/rules.zig");
    const values = @import("lang/css/values.zig");
    comptime {
        @setEvalBranchQuota(4_000_000);
        const body = (rules.rule(sheet, selector) catch |err| @compileError("css: " ++ @errorName(err) ++ " before the rule " ++ selector)) orelse
            @compileError("css: no rule " ++ selector);
        var result: T = undefined;
        for (std.meta.fieldNames(T)) |field| {
            const name = "--" ++ prefix ++ dashed(field);
            const text = (rules.property(body, name) catch |err| @compileError("css: " ++ @errorName(err) ++ " in the rule " ++ selector)) orelse
                @compileError("css: no " ++ name ++ " in the rule " ++ selector);
            const Kind = @TypeOf(@field(result, field));
            const wrong = "css: " ++ name ++ " can't be " ++ text;
            if (@typeInfo(Kind) == .int) {
                @field(result, field) = values.pixels(Kind, text) catch @compileError(wrong);
            } else {
                const found = values.color(text) catch @compileError(wrong);
                @field(result, field) = .{ .r = found.r, .g = found.g, .b = found.b, .a = found.a };
            }
        }
        return result;
    }
}

fn dashed(comptime name: []const u8) []const u8 {
    var result: [name.len]u8 = name[0..name.len].*;
    std.mem.replaceScalar(u8, &result, '_', '-');
    const kept = result;
    return &kept;
}
