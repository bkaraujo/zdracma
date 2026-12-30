//! Use cases of the reporting context: reads the ledger, changes nothing.
const std = @import("std");
const Allocator = std.mem.Allocator;

const ledgers = @import("domain/ledger/ledger.zig");
const evolutions = @import("domain/reporting/evolution.zig");
const worths = @import("domain/reporting/net_worth.zig");
const date = @import("domain/shared/date.zig");
const refusals = @import("domain/shared/refusal.zig");

const EvolutionOutcome = refusals.Outcome(evolutions.Evolution);
const NetWorthOutcome = refusals.Outcome(worths.NetWorth);

/// The reports of the domain on `ledger`, as they are; those ready for the screens are in the other use cases.
pub const ReportingUseCase = struct {
    ledger: *const ledgers.Ledger,

    /// Income and expense month by month. The result lives in `scratch`.
    pub fn evolution(self: ReportingUseCase, scratch: Allocator, spec: evolutions.Spec) Allocator.Error!EvolutionOutcome {
        return evolutions.evolution(self.ledger, scratch, spec);
    }

    /// Assets less liabilities, month by month. The result lives in `scratch`.
    pub fn netWorth(self: ReportingUseCase, scratch: Allocator, first: date.YearMonth, span: u16) Allocator.Error!NetWorthOutcome {
        return worths.netWorth(self.ledger, scratch, first, span);
    }
};
