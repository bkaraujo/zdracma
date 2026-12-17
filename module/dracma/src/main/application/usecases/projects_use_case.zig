//! Use cases of the projects (projects, items, links to transaction legs) context. None yet: they come with the screens that need them.
const ledgers = @import("domain/ledger/ledger.zig");

pub const ProjectsUseCase = struct {
    ledger: *ledgers.Ledger,
};
