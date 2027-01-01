//! The types of `shell/shell`. The functions are in `shell.zig`; a type names the ones that are its methods.
const date = @import("commons/time.zig").date;
/// Light, dark, or as the system is (`Shell.system`): the scheme the user prefers.
const Choice = @import("domain/preferences.zig").Scheme;
const shell = @import("infrastructure/ui/shell/shell/shell.zig");
const themes = @import("infrastructure/ui/toolkit.zig").theme;
const editors = @import("infrastructure/ui/widgets.zig").editor;

/// The screens of the app. The names also go to the log and are the keys of the menu's items.
pub const Screen = enum {
    home,
    statement,
    installments,
    budget,
    projects,
    evolution,
    net_worth,
    importing,
    chart,
    conflicts,
    ledger,
    settings,
    admin,
};

/// The groups of the menu, each opened alone: reports, records and entries.
pub const Group = enum { reports, records, entries };

/// What the menu asks of the session: Escolher livro (the brand), or Sair.
pub const Ask = enum { choose, sign_out };

/// The tools of the screen, at the top of the content: the period, by month or year, the search (a screen may keep
/// its own, as Projetos at its side) and the label of its action.
pub const Top = struct { period: Period = .month, search: bool = true, action: ?[]const u8 = null, tools: Tools = .none };

/// The buttons a screen has besides its action: Considerar planejados and Exportar of Evolução, Copiar realizado, Limpar
/// and Salvar of Orçamento.
pub const Tools = enum { none, evolution, budget };

/// The one of them pressed on this frame.
pub const Tool = enum { copy, clear, save, exporting };

/// What the period at the top of a screen steps by; `none`: the screen has no period.
pub const Period = enum { none, month, year };

/// The state of the frame around the screens: which one shows, its period and search, the menu and the theme.
pub const Shell = struct {
    screen: Screen = .home,
    period: date.YearMonth = .{ .year = 2000, .month = 1 },
    /// The theme chosen; `system` follows `system`, the system's when the app opened.
    choice: Choice = .system,
    system: themes.Scheme = .light,
    /// The group open in the menu, if any; when the screen changes, its own opens.
    opened: ?Group = .reports,
    shown: Screen = .home,
    search: editors.Editor,
    /// Considerar planejados, of Evolução.
    planned: bool = true,
    /// The tool of the screen pressed on this frame.
    tool: ?Tool = null,
    /// The ledger and the user of the session, as the brand shows them (`Livro Casa · Bruno`); null without one.
    signed: ?[]const u8 = null,
    /// What the menu asked of the session on this frame, for the app to do.
    asked: ?Ask = null,
    /// The user of the session may enter the administrator mode: Administração shows in the foot.
    admin: bool = false,
    /// The scale the side bar is described in (its font); the rest is in the UI's.
    side_scale: u16 = 120,

    pub const init = shell.init;
    pub const deinit = shell.deinit;
    pub const renew = shell.renew;
    pub const scheme = shell.scheme;
    pub const begin = shell.begin;
    pub const end = shell.end;
    pub const button = shell.button;
};
