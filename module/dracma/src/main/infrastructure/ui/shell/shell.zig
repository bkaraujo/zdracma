//! The screen's frame, after the prototype: the side menu (the logo and the name, the screens in groups that open and
//! close, the month closed, light, dark or the system's), the top bar (only the name of the screen, as in the menu, in
//! its middle) and the content: the screen's tools (period, search and its action) on a row at its top, then the
//! screen itself. Alt+Left and Alt+Right move the period; Alt+Up and Alt+Down go to the screen before or after in the
//! menu.
//!
//! The interface of `shell/shell/`, for the rest of `shell/` and for `shell.zig`, which gives it out.
pub const Choice = @import("domain/preferences.zig").Scheme;
const shell = @import("infrastructure/ui/shell/shell/shell.zig");
pub const groupOf = shell.groupOf;
pub const group_titles = shell.group_titles;
pub const groups = shell.groups;
pub const month_names = shell.month_names;
pub const order = shell.order;
pub const periodText = shell.periodText;
pub const side_id = shell.side_id;
pub const titles = shell.titles;
const types = @import("infrastructure/ui/shell/shell/types.zig");
pub const Ask = types.Ask;
pub const Group = types.Group;
pub const Period = types.Period;
pub const Screen = types.Screen;
pub const Shell = types.Shell;
pub const Tool = types.Tool;
pub const Tools = types.Tools;
pub const Top = types.Top;
