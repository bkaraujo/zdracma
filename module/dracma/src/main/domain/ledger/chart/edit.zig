//! Rules of creating, editing and inactivating accounts. Each function only decides: it answers the account to be
//! written with `Chart.put`. `scratch` is an arena, and the answer borrows from it, from the spec and from the chart.
const std = @import("std");
const Allocator = std.mem.Allocator;

const texts = @import("commons/text.zig");
const charts = @import("domain/ledger/chart/types.zig");
const Account = charts.Account;
const Chart = charts.Chart;
const kind = @import("domain/ledger/kind.zig");
const Limit = @import("domain/shared.zig").limit.Limit;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const refusal = @import("domain/shared.zig").refusal;
const Refusal = refusal.Refusal;

const Outcome = refusal.Outcome(Account);

/// The name of an account, in characters.
pub const account_name = Limit.of(.{ .id = "account.name", .min = 2, .max = 60 });
pub const name_min = account_name.min;
pub const name_max = account_name.max;

/// An account as it is asked for. The days are those of a card: null in an edit keeps the stored ones.
pub const CreateSpec = struct { id: Id, name: []const u8, type: kind.Type, parent: ?Id, closing_day: ?u8 = null, due_day: ?u8 = null };
pub const UpdateSpec = CreateSpec;
/// An account made inactive, or active again; those under it are frozen with it (`Chart.frozen`).
pub const Inactivation = struct { id: Id, inactive: bool };

pub fn create(chart: *const Chart, scratch: Allocator, spec: CreateSpec) Allocator.Error!Outcome {
    const name = try cleanName(scratch, spec.name);
    if (nameRefusal(name)) |refused| return .{ .refused = refused };
    const parent_id = spec.parent orelse return .{ .refused = Refusal.rule("account.parent.required") };
    const parent = chart.find(parent_id) orelse return .{ .refused = missing(parent_id) };
    if (isFinance(parent.type)) return .{ .refused = Refusal.rule("account.parent.not_accounting") };
    if (!fits(spec.type, chart.rootOf(parent).type)) return .{ .refused = Refusal.rule("account.type.mismatch") };
    if (!hasRoom(chart, parent)) return .{ .refused = tooDeep() };
    if (try namesake(chart, scratch, spec, parent_id, name)) return .{ .refused = duplicate(name) };
    return .{ .done = written(spec, name) };
}

pub fn update(chart: *const Chart, scratch: Allocator, spec: UpdateSpec) Allocator.Error!Outcome {
    const name = try cleanName(scratch, spec.name);
    if (nameRefusal(name)) |refused| return .{ .refused = refused };
    if (financeParent(chart, spec.parent)) |refused| return .{ .refused = refused };
    const stored = chart.find(spec.id) orelse return .{ .refused = missing(spec.id) };
    if (isFinance(spec.type) and chart.hasChildren(spec.id)) return .{ .refused = Refusal.rule("account.group.not_accounting") };
    const parent_id = spec.parent orelse return updateRoot(stored, spec, name);
    const before = stored.parent orelse return .{ .refused = Refusal.rule("account.root.not_movable") };
    if (try moveRefusal(chart, scratch, spec, parent_id)) |refused| return .{ .refused = refused };
    const stays = ids.eql(before, parent_id) and try sameName(scratch, stored.name, name);
    if (!stays and try namesake(chart, scratch, spec, parent_id, name)) return .{ .refused = duplicate(name) };
    return .{ .done = rewritten(stored, spec, name) };
}

fn financeParent(chart: *const Chart, parent_id: ?Id) ?Refusal {
    const id = parent_id orelse return null;
    const parent = chart.find(id) orelse return null;
    return if (isFinance(parent.type)) Refusal.rule("account.parent.not_accounting") else null;
}

fn sameName(scratch: Allocator, a: []const u8, b: []const u8) Allocator.Error!bool {
    return std.mem.eql(u8, try texts.normalize(scratch, a), try texts.normalize(scratch, b));
}

pub fn inactivate(chart: *const Chart, id: Id, inactive: bool) refusal.Outcome(Inactivation) {
    const account = chart.find(id) orelse return .{ .refused = missing(id) };
    if (account.parent == null) return .{ .refused = Refusal.rule("account.root.not_inactivable") };
    return .{ .done = .{ .id = id, .inactive = inactive } };
}

/// A root keeps having no parent, and its type.
fn updateRoot(stored: *const Account, spec: UpdateSpec, name: []const u8) Outcome {
    if (stored.parent != null) return .{ .refused = Refusal.rule("account.parent.required") };
    if (spec.type != stored.type) return .{ .refused = Refusal.rule("account.type.mismatch") };
    return .{ .done = rewritten(stored, spec, name) };
}

fn moveRefusal(chart: *const Chart, scratch: Allocator, spec: UpdateSpec, parent_id: Id) Allocator.Error!?Refusal {
    const parent = chart.find(parent_id) orelse return missing(parent_id);
    if (chart.within(parent_id, spec.id)) return Refusal.rule("account.parent.cycle");
    const root = chart.rootOf(parent).type;
    if (!fits(spec.type, root)) return Refusal.rule("account.type.mismatch");
    const top = chart.depth(chart.get(spec.id));
    var deepest = top;
    for ((try chart.subtree(scratch, spec.id))[1..]) |id| {
        const account = chart.get(id);
        if (!fits(account.type, root)) return Refusal.rule("account.type.mismatch");
        deepest = @max(deepest, chart.depth(account));
    }
    // What is already deeper than the limit may still be renamed, or brought up.
    const moved = chart.depth(parent) + 1 + deepest - top;
    return if (charts.account_depth.over(moved) and moved > deepest) tooDeep() else null;
}

fn tooDeep() Refusal {
    return Refusal.rule("account.depth.max").with("max", .{ .plain = charts.depth_max });
}

/// Whether an account of type `t` suits `parent`: an accounting account whose root takes the type, however deep.
pub fn takes(chart: *const Chart, parent: *const Account, t: kind.Type) bool {
    return !isFinance(parent.type) and fits(t, chart.rootOf(parent).type);
}

/// Whether an account of type `t` can go under `parent`: as `create` decides it, apart from its name (the groups a
/// form offers).
pub fn accepts(chart: *const Chart, parent: *const Account, t: kind.Type) bool {
    return takes(chart, parent, t) and hasRoom(chart, parent);
}

/// Whether an account under `parent` would still be within the limit of levels.
pub fn hasRoom(chart: *const Chart, parent: *const Account) bool {
    return !charts.account_depth.over(chart.depth(parent) + 1);
}

/// An accounting type is the one of the root; a financial one hangs from a root of the balance sheet.
fn fits(t: kind.Type, root: kind.Type) bool {
    if (isFinance(t)) return kind.flags(root).balance_sheet;
    return t == root;
}

fn isFinance(t: kind.Type) bool {
    return kind.flags(t).nature == .finance;
}

fn cleanName(scratch: Allocator, name: []const u8) Allocator.Error![]const u8 {
    return texts.compose(scratch, texts.strip(name));
}

fn nameRefusal(name: []const u8) ?Refusal {
    const length = texts.length(name);
    if (account_name.under(length)) return Refusal.validation("account.name.min_length").with("min", .{ .plain = name_min });
    if (account_name.over(length)) return Refusal.validation("account.name.too_long").with("max", .{ .plain = name_max });
    return null;
}

/// Whether another daughter of the parent of `spec` has the same normalized name.
fn namesake(chart: *const Chart, scratch: Allocator, spec: CreateSpec, parent: Id, name: []const u8) Allocator.Error!bool {
    const wanted = try texts.normalize(scratch, name);
    for (try chart.children(scratch, parent)) |id| {
        if (ids.eql(id, spec.id)) continue;
        if (std.mem.eql(u8, try texts.normalize(scratch, chart.get(id).name), wanted)) return true;
    }
    return false;
}

fn written(spec: CreateSpec, name: []const u8) Account {
    return .{ .id = spec.id, .parent = spec.parent, .name = name, .type = spec.type, .closing_day = spec.closing_day, .due_day = spec.due_day };
}

/// What the spec does not give of a card, its days of closing and of payment, stays as stored.
fn rewritten(stored: *const Account, spec: UpdateSpec, name: []const u8) Account {
    var result = written(spec, name);
    result.inactive = stored.inactive;
    result.closing_day = spec.closing_day orelse stored.closing_day;
    result.due_day = spec.due_day orelse stored.due_day;
    return result;
}

fn missing(id: Id) Refusal {
    return Refusal.notFound("account.not_found").with("id", .{ .id = id });
}

fn duplicate(name: []const u8) Refusal {
    return Refusal.rule("account.name.duplicate").with("name", .{ .text = name });
}
