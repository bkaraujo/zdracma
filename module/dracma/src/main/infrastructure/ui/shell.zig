//! What holds the screens: `Application`, the whole window; `Shell`, the menu, the top bar and the month; `book`, the ledger on
//! the screen; `actions`, the changes the screens ask; `runner` and `Background`, the queues of what waits.
//!
//! The public API of `ui/shell`: the files of `infrastructure/ui/shell/` are private, and the build refuses them to the
//! rest of the code (`layer`).
pub const actions = @import("infrastructure/ui/shell/actions.zig");
const app = @import("infrastructure/ui/shell/app.zig");
pub const Application = app.Application;
const background = @import("infrastructure/ui/shell/background.zig");
pub const Background = background.Background;
pub const book = @import("infrastructure/ui/shell/book.zig");
pub const copy = @import("infrastructure/ui/shell/copy.zig");
pub const home = @import("infrastructure/ui/shell/home.zig");
pub const runner = @import("infrastructure/ui/shell/runner.zig");
const shell = @import("infrastructure/ui/shell/shell.zig");
pub const Ask = shell.Ask;
pub const Choice = shell.Choice;
pub const Group = shell.Group;
pub const Period = shell.Period;
pub const Screen = shell.Screen;
pub const Shell = shell.Shell;
pub const Tool = shell.Tool;
pub const Tools = shell.Tools;
pub const Top = shell.Top;
pub const groupOf = shell.groupOf;
pub const group_titles = shell.group_titles;
pub const groups = shell.groups;
pub const month_names = shell.month_names;
pub const order = shell.order;
pub const periodText = shell.periodText;
pub const side_id = shell.side_id;
pub const titles = shell.titles;
