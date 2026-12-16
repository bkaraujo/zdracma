// imports: 20
//! The screens of the app: what each shows in the top bar, its state and its frame. Without a book (no place on
//! disk) or with an empty one, the screens of the ledger show why and how to start.
const std = @import("std");
const uis = @import("ui/ui.zig");
const themes = @import("ui/theme.zig");
const texts = @import("ui/widgets/text.zig");
const cards = @import("ui/widgets/card.zig");
const shells = @import("app/shell.zig");
const contexts = @import("app/screens/context.zig");
const charts = @import("app/screens/chart.zig");
const statements = @import("app/screens/statement.zig");
const installments = @import("app/screens/installments.zig");
const evolutions = @import("app/screens/evolution.zig");
const worths = @import("app/screens/net_worth.zig");
const budgets = @import("app/screens/budget.zig");
const projects = @import("app/screens/projects.zig");
const importings = @import("app/screens/importing.zig");
const conflicts = @import("app/screens/conflicts.zig");
const starts = @import("app/screens/start.zig");
const Ui = uis.Ui;
const Screen = shells.Screen;

pub const Context = contexts.Context;

/// The tools of each screen, at the top of its content.
pub fn top(screen: Screen) shells.Top {
    return switch (screen) {
        .home, .settings, .about, .gallery => .{ .period = .none, .search = false },
        .statement => .{ .action = "Lançar" },
        .installments => .{},
        .budget, .evolution, .net_worth => .{ .period = .year },
        .chart => .{ .period = .none, .action = "Nova conta" },
        .projects => .{ .period = .none, .search = false, .action = "Novo projeto" },
        .importing, .conflicts => .{ .period = .none },
    };
}

pub const Screens = struct {
    /// What the last try to load the example said.
    said: []const u8 = "",
    chart: charts.Chart,
    statement: statements.Statement,
    installments: installments.Installments = .{},
    evolution: evolutions.Evolution = .{},
    net_worth: worths.NetWorth = .{},
    budget: budgets.Budget = .{},
    projects: projects.Projects,
    importing: importings.Importing,
    conflicts: conflicts.Conflicts = .{},
    start: starts.Start = .{},

    pub fn init(gpa: std.mem.Allocator) Screens {
        return .{ .chart = .init(gpa), .statement = .init(gpa), .projects = .init(gpa), .importing = .init(gpa) };
    }

    pub fn deinit(self: *Screens) void {
        self.chart.deinit();
        self.statement.deinit();
        self.projects.deinit();
        self.importing.deinit();
    }

    /// The content of `screen`, inside the shell.
    pub fn build(self: *Screens, ui: *Ui, theme: *const themes.Theme, screen: Screen, context: ?*Context) !void {
        const abouts = @import("app/screens/about.zig");
        if (screen == .about) return abouts.build(ui, theme);
        const book = context orelse return missing(ui, theme);
        if (screen == .chart) return self.chart.build(ui, theme, book);
        if (screen == .importing) return self.importing.build(ui, theme, book);
        if (screen == .conflicts) return self.conflicts.build(ui, theme, book);
        if (book.book.ledger().transactions.all().len == 0) return self.empty(ui, theme, book);
        return switch (screen) {
            .home => self.start.build(ui, theme, book),
            .statement => self.statement.build(ui, theme, book),
            .installments => self.installments.build(ui, theme, book),
            .evolution => self.evolution.build(ui, theme, book),
            .net_worth => self.net_worth.build(ui, theme, book),
            .budget => self.budget.build(ui, theme, book),
            // Projetos; the gallery and Configuração are built by the app.
            else => self.projects.build(ui, theme, book),
        };
    }

    /// What goes over the shell: dialogs and drawers.
    pub fn overlays(self: *Screens, ui: *Ui, theme: *const themes.Theme, screen: Screen, context: ?*Context) !void {
        const book = context orelse return;
        switch (screen) {
            .chart => try self.chart.overlays(ui, theme, book),
            .statement => try self.statement.overlays(ui, theme, book),
            .budget => try self.budget.overlays(ui, theme, book),
            .projects => try self.projects.overlays(ui, theme, book),
            .importing => try self.importing.overlays(ui, theme, book),
            .conflicts => try self.conflicts.overlays(ui, theme, book),
            else => {},
        }
    }

    fn empty(self: *Screens, ui: *Ui, theme: *const themes.Theme, context: *Context) !void {
        try cards.begin(ui, theme, .{ .name = "empty" }, .{ .width = .fit });
        try texts.label(ui, theme, .{ .name = "title" }, "Seu livro está vazio", .{ .kind = .title });
        const text = "Lance a primeira movimentação, ou carregue um livro de exemplo para conhecer as telas.";
        try texts.label(ui, theme, .{ .name = "text" }, text, .{ .kind = .muted });

        const buttons = @import("ui/widgets/button.zig");

        const samples = @import("app/sample.zig");
        if (try buttons.button(ui, theme, .{ .name = "sample" }, "Carregar dados de exemplo", .{ .kind = .primary })) {
            self.said = if (samples.fill(context.book, context.scratch, context.today)) "" else |_| "Não foi possível carregar o exemplo.";
            if (self.said.len == 0) context.book.notice.set("Dados de exemplo carregados");
        }
        if (self.said.len > 0) try texts.label(ui, theme, .{ .name = "said" }, self.said, .{ .color = theme.palette.negative });
        try cards.end(ui);
    }
};

fn missing(ui: *Ui, theme: *const themes.Theme) !void {
    try cards.begin(ui, theme, .{ .name = "missing" }, .{ .width = .fit });
    try texts.label(ui, theme, .{ .name = "title" }, "Nenhum livro aberto", .{ .kind = .title });
    const text = "O livro não pôde ser aberto em $XDG_DATA_HOME/dracma (ou ~/.local/share/dracma).";
    try texts.label(ui, theme, .{ .name = "text" }, text, .{ .kind = .muted });
    try cards.end(ui);
}
