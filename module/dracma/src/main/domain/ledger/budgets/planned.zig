//! What a budget may be of.
const Chart = @import("domain/ledger/chart/types.zig").Chart;
const Id = @import("domain/shared.zig").id.Id;

/// Whether the account may be planned: it is of income or expense.
pub fn plans(chart: *const Chart, account: Id) bool {
    const found = chart.find(account) orelse return false;

    const kind = @import("domain/ledger/kind.zig");
    return kind.flags(chart.rootOf(found).type).evolution;
}
