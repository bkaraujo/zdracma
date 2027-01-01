// imports: 14
//! Where the data are kept: in the device (`journal`, `snapshot`, `codec`, `settings_file`, `export_file`), and in the
//! database, for the standalone mode (`PostgresAccessDirectory`, `FinanceLedger`) and for the server
//! (`server_access_directory`, `ServerLedger`); `startup` prepares the database and claims it.
//!
//! The public API of `persistence`: the files of `infrastructure/persistence/` are private, and the build refuses them
//! to the rest of the code (`layer`).
pub const access_rows = @import("infrastructure/persistence/access_rows.zig");
pub const codec = @import("infrastructure/persistence/codec.zig");
pub const export_file = @import("infrastructure/persistence/export_file.zig");
const finance_ledger = @import("infrastructure/persistence/finance_ledger.zig");
pub const FinanceLedger = finance_ledger.FinanceLedger;
pub const health_queries = @import("infrastructure/persistence/health_queries.zig");
pub const journal = @import("infrastructure/persistence/journal.zig");
const postgres_access_directory = @import("infrastructure/persistence/postgres_access_directory.zig");
pub const PostgresAccessDirectory = postgres_access_directory.PostgresAccessDirectory;
pub const startup = @import("infrastructure/persistence/schema/startup.zig");
pub const server_access_directory = @import("infrastructure/persistence/server_access_directory.zig");
const server_ledger = @import("infrastructure/persistence/server_ledger.zig");
pub const ServerLedger = server_ledger.ServerLedger;
pub const settings_file = @import("infrastructure/persistence/settings_file.zig");
pub const snapshot = @import("infrastructure/persistence/snapshot.zig");
const standalone_probe = @import("infrastructure/persistence/standalone_probe.zig");
pub const StandaloneProbe = standalone_probe.StandaloneProbe;
const totals_recount = @import("infrastructure/persistence/totals_recount.zig");
pub const ServerTotals = totals_recount.ServerTotals;
pub const SessionTotals = totals_recount.SessionTotals;
