//! What a reader takes out of a file, cleaned and added up.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("domain/importing/document/types.zig");
const Document = types.Document;
const ParsedLine = types.ParsedLine;
const money = @import("domain/shared.zig").money;

/// The line with the name a transaction takes: composed, without spaces at the ends, and cut where it is too long.
pub fn clean(a: Allocator, line: ParsedLine) Allocator.Error!ParsedLine {
    const texts = @import("commons/text.zig");
    const checks = @import("domain/ledger.zig").transaction.check;
    var result = line;
    result.name = texts.strip(texts.cut(texts.strip(try texts.compose(a, line.name)), checks.description_max));
    return result;
}

pub fn total(self: Document) money.Money {
    var result: money.Money = .zero;
    for (self.lines) |line| result = result.plus(line.amount);
    return result;
}
