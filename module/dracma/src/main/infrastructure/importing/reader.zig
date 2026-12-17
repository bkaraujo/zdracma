//! The documents of the banks: a PDF is read in lines of cells and given to the first layout that knows it; any other
//! file is taken as text, and read if it is the CSV of Flash. Nothing is guessed.
const std = @import("std");
const Allocator = std.mem.Allocator;

const documents = @import("domain/importing/document.zig");
const Document = documents.Document;
const refusals = @import("domain/shared/refusal.zig");

const Outcome = refusals.Outcome(Document);

/// Greater than this is not a statement.
pub const size_max = 10 * 1024 * 1024;

/// `a` is an arena: the document borrows from it and from `bytes`. The password is wiped.
pub fn read(a: Allocator, bytes: []const u8, password: ?[]u8) Allocator.Error!Outcome {
    defer if (password) |secret| std.crypto.secureZero(u8, secret);
    if (bytes.len == 0) return refused("import.file.required");
    if (bytes.len > size_max) return refused("import.file.too_large");
    if (!std.mem.startsWith(u8, bytes, "%PDF")) return csv(a, bytes);

    const pdf = @import("commons/pdf/text.zig");
    const lines = pdf.read(a, bytes, password orelse "") catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.Password => return refused("import.password"),
        error.Unreadable => return refused("import.unreadable"),
    };
    return known(a, try layoutOf(a, lines));
}

fn csv(a: Allocator, bytes: []const u8) Allocator.Error!Outcome {
    const text = if (std.mem.startsWith(u8, bytes, "\u{feff}")) bytes[3..] else bytes;
    if (!std.unicode.utf8ValidateSlice(text)) return refused("import.unreadable");

    const flash = @import("infrastructure/importing/layout/flash.zig");
    return known(a, if (flash.accepts(text)) try flash.parse(a, text) else null);
}

fn layoutOf(a: Allocator, lines: anytype) Allocator.Error!?Document {
    const btg = @import("infrastructure/importing/layout/btg.zig");

    const sicoob = @import("infrastructure/importing/layout/sicoob.zig");

    const santander = @import("infrastructure/importing/layout/santander.zig");

    const consolidated = @import("infrastructure/importing/layout/consolidated.zig");

    const btg_invoice = @import("infrastructure/importing/layout/btg_invoice.zig");

    const santander_invoice = @import("infrastructure/importing/layout/santander_invoice.zig");
    inline for (.{ btg_invoice, santander_invoice, btg, sicoob, santander, consolidated }) |layout| {
        if (try layout.accepts(a, lines)) return layout.parse(a, lines);
    }
    return null;
}

fn known(a: Allocator, document: ?Document) Allocator.Error!Outcome {
    var found = document orelse return refused("import.layout");
    found.lines = try moving(a, found.lines);
    return .{ .done = found };
}

/// A line of no money (an annual fee that was waived) moves nothing: a transaction cannot be made of it.
fn moving(a: Allocator, lines: []const documents.ParsedLine) Allocator.Error![]const documents.ParsedLine {
    var kept: std.ArrayList(documents.ParsedLine) = .empty;
    for (lines) |line| {
        if (!line.amount.isZero()) try kept.append(a, line);
    }
    return kept.items;
}

fn refused(key: []const u8) Outcome {
    return .{ .refused = .validation(key) };
}
