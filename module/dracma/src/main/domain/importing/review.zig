//! A document seen against the account it goes into: what is new, and where each line would go.
const std = @import("std");
const Allocator = std.mem.Allocator;

const cycles = @import("domain/importing/cycle.zig");
const documents = @import("domain/importing/document.zig");
const Document = documents.Document;
const ParsedLine = documents.ParsedLine;
const duplicates = @import("domain/importing/duplicates.zig");
const history = @import("domain/importing/history.zig");
const rules = @import("domain/importing/rule.zig");
const targets = @import("domain/importing/targets.zig");
const ledgers = @import("domain/ledger/ledger.zig");
const Ledger = ledgers.Ledger;
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const refusals = @import("domain/shared/refusal.zig");

/// Only a `new` line may be written; a `duplicate` is already in the account, a `closed` one is of a closed month.
pub const Status = enum { new, duplicate, closed };
/// Where the category of a line came from; `none` when it has no category.
pub const Source = enum { rule, history, none };

/// A line of the document, whether it may be imported, and what is proposed for it.
pub const Line = struct {
    parsed: ParsedLine,
    status: Status,
    category: ?Id,
    source: Source,
    suggestion: history.Suggestion,
    /// The rule of the name, whose description and note the line takes; its category too, when `source` says so.
    rule: ?rules.Rule = null,
    /// Only for a new credit.
    targets: []const targets.Target,

    /// What the line is described with before anyone types: what the rule says, or the most used for the name.
    pub fn described(self: Line) ?[]const u8 {
        if (self.rule) |rule| if (rule.description) |text| return text;
        return if (self.suggestion.descriptions.len == 0) null else self.suggestion.descriptions[0];
    }

    /// The note the line is written with.
    pub fn note(self: Line) ?[]const u8 {
        return if (self.rule) |rule| rule.note else null;
    }

    /// The prefix the name starts with; blank without one.
    pub fn prefix(self: Line) []const u8 {
        return if (self.rule) |rule| rule.prefix else "";
    }
};

/// The document against `account`, its lines in the order of the file; `cycle` is null when it shows no days.
pub const Review = struct { account: Id, lines: []const Line, cycle: ?cycles.Cycle = null };

/// The accounts a document may go into, in the order of the chart.
pub fn accounts(ledger: *const Ledger, a: Allocator) Allocator.Error![]const Id {
    var result: std.ArrayList(Id) = .empty;
    for (try ledger.chart.ordered(a, try ledger.chart.rootIds(a))) |id| {
        if (offered(ledger, id)) try result.append(a, id);
    }
    return result.items;
}

fn offered(ledger: *const Ledger, id: Id) bool {
    const account = ledger.chart.find(id) orelse return false;

    const kind = @import("domain/ledger/kind.zig");
    return kind.flags(account.type).statement and !ledger.chart.frozen(id);
}

/// The first account the document fits with the issuer in its name, or the first it fits.
pub fn likely(ledger: *const Ledger, a: Allocator, document: Document) Allocator.Error!refusals.Outcome(Id) {
    var fitting: std.ArrayList(Id) = .empty;
    for (try accounts(ledger, a)) |id| {
        if (cycles.fits(ledger.chart.get(id), document)) try fitting.append(a, id);
    }
    const list = fitting.items;
    if (list.len == 0) return .{ .refused = .validation("import.account.invalid") };

    const texts = @import("commons/text.zig");
    const wanted = try texts.normalize(a, @tagName(document.issuer));
    for (list) |id| {
        const name = try texts.normalize(a, ledger.chart.get(id).name);
        if (std.mem.find(u8, name, wanted) != null) return .{ .done = id };
    }
    return .{ .done = list[0] };
}

pub fn review(ledger: *const Ledger, a: Allocator, document: Document, account: Id) Allocator.Error!refusals.Outcome(Review) {
    if (!offered(ledger, account) or !cycles.fits(ledger.chart.get(account), document)) {
        return .{ .refused = .validation("import.account.invalid") };
    }
    var seen = try duplicates.seen(ledger, a, account, document);
    const index: history.Index = try .init(ledger, a);
    const lines = try a.alloc(Line, document.lines.len);
    for (lines, document.lines) |*line, sent| {
        const parsed = try documents.clean(a, sent);
        line.* = try lineOf(&index, a, account, parsed);
        line.status = statusOf(ledger, &seen, parsed);
        if (line.status == .new) line.targets = try targetsOf(ledger, a, account, parsed);
    }
    const cycle = cycles.of(ledger.chart.get(account), document);
    return .{ .done = .{ .account = account, .lines = lines, .cycle = cycle } };
}

fn statusOf(ledger: *const Ledger, seen: *duplicates.Seen, line: ParsedLine) Status {
    if (ledger.isClosed(line.date)) return .closed;
    return if (seen.take(line)) .duplicate else .new;
}

/// The category of the rule of the name, or else of the history.
fn lineOf(index: *const history.Index, a: Allocator, account: Id, parsed: ParsedLine) Allocator.Error!Line {
    const suggestion = try index.suggest(a, account, parsed.name);
    const category = suggestion.category;
    var result: Line = .{ .parsed = parsed, .status = .new, .category = category, .source = .none, .suggestion = suggestion, .targets = &.{} };
    if (suggestion.category != null) result.source = .history;
    if (try index.ledger.rules.of(a, parsed.name)) |rule| {
        result.rule = rule;
        // The rule may have no category, or one made inactive after it.
        const wanted = rule.category orelse return result;
        if (index.ledger.chart.frozen(wanted)) return result;
        result.category = wanted;
        result.source = .rule;
    }
    return result;
}

fn targetsOf(ledger: *const Ledger, a: Allocator, account: Id, line: ParsedLine) Allocator.Error![]const targets.Target {
    // The amount is what the line does to the balance.
    if (!line.amount.isPositive()) return &.{};
    return targets.targetsOf(ledger, a, account, line);
}
