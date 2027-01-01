//! Plano de contas: the tree of the five roots, each account with its type, and no balance (so it needs the accounts
//! alone, never the transactions); open and close the groups; the tools of a row are icons: a green "+" adds under it
//! (a root has only this one, an account of the last level does not have it), a pencil changes it, a padlock inactivates
//! or reactivates it, a red trash can deletes it. The rows come from the report of Plano de contas
//! (`form/reported.zig`): in the client mode the server computes them.
//!
//! The interface of `screens/chart/`, for the rest of `screens/`.
const chart_types = @import("infrastructure/ui/screens/chart/types.zig");
pub const Chart = chart_types.Chart;
