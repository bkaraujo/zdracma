// imports: 22
//! The components the screens are made of, one namespace each.
//!
//! The public API of `ui/widgets`: the files of `infrastructure/ui/widgets/` are private, and the build refuses them to
//! the rest of the code (`layer`).
pub const badge = @import("infrastructure/ui/widgets/badge.zig");
pub const button = @import("infrastructure/ui/widgets/button.zig");
pub const card = @import("infrastructure/ui/widgets/card.zig");
pub const cell = @import("infrastructure/ui/widgets/cell.zig");
pub const chart = @import("infrastructure/ui/widgets/chart.zig");
pub const dialog = @import("infrastructure/ui/widgets/dialog.zig");
pub const dropdown = @import("infrastructure/ui/widgets/dropdown.zig");
pub const editor = @import("infrastructure/ui/widgets/editor.zig");
pub const field = @import("infrastructure/ui/widgets/field.zig");
pub const grid = @import("infrastructure/ui/widgets/grid.zig");
pub const icon = @import("infrastructure/ui/widgets/icon.zig");
pub const list = @import("infrastructure/ui/widgets/list.zig");
pub const money = @import("infrastructure/ui/widgets/money.zig");
pub const nav = @import("infrastructure/ui/widgets/nav.zig");
pub const picker = @import("infrastructure/ui/widgets/picker.zig");
pub const scroller = @import("infrastructure/ui/widgets/scroller.zig");
pub const search = @import("infrastructure/ui/widgets/search.zig");
pub const table = @import("infrastructure/ui/widgets/table.zig");
pub const tabs = @import("infrastructure/ui/widgets/tabs.zig");
pub const text = @import("infrastructure/ui/widgets/text.zig");
pub const toast = @import("infrastructure/ui/widgets/toast.zig");
pub const tree = @import("infrastructure/ui/widgets/tree.zig");
