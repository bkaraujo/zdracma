// imports: 40
//! The routes of the screens the server computes, under `/api/v1/ledgers/{ledger}`, in Protocol Buffers
//! (`http/wire/screen_wire.zig`, `report_wire.zig`): what Extrato, Parcelamentos, Plano de contas, Projetos, Orçamento,
//! Início, Evolução and Patrimônio show comes ready, so
//! that a client only draws it; and what they write (Lançar, Excluir, accounts, projects, the budget) goes through the use
//! case of changes, as the desktop's. The reads take what they show in the query:
//! `year`, `month`, `search`, and for the Extrato `show` (`realized`, `planned`, else both) and `accounts` (the ids
//! checked, by commas; none for those of their type). What depends on today takes `day`, the one of the browser (days since
//! 1970-01-01): the server's clock is in another time zone. A write keeps only on the version it read (`SharedLedger.keep`):
//! another change kept in between answers 409 (`ledger.changed`).
const std = @import("std");
const Allocator = std.mem.Allocator;

const shared = @import("application/ports/shared_ledger.zig");
const drawers = @import("application/usecases/drawer_use_case.zig");
const entries = @import("application/usecases/entries_use_case.zig");
const overview = @import("application/usecases/overview_use_case.zig");
const planning = @import("application/usecases/planning_use_case.zig");
const reviewing = @import("application/usecases/review_use_case.zig");
const worth = @import("application/usecases/worth_use_case.zig");
const http = @import("commons/protocol/http.zig");
const web = @import("commons/web.zig");
const access = @import("domain/access/access.zig");
const Need = access.Need;
const budgets = @import("domain/budget/budget.zig");
const events = @import("domain/replication/event.zig");
const replicas = @import("domain/replication/replica.zig");
const Refusal = @import("domain/shared.zig").refusal.Refusal;
const date = @import("domain/shared.zig").date;
const ids = @import("domain/shared.zig").id;
const answers = @import("infrastructure/http/server/answers.zig");
const backends = @import("infrastructure/http/server/backend.zig");
const guards = @import("infrastructure/http/server/guard.zig");
const entry_wire = @import("infrastructure/http/wire/entry_wire.zig");
const import_wire = @import("infrastructure/http/wire/import_wire.zig");
const report_wire = @import("infrastructure/http/wire/report_wire.zig");
const wire = @import("infrastructure/http/wire/screen_wire.zig");

/// What the routes of the screens share: the context of their handlers.
pub const ScreenRoutes = struct {
    backend: backends.Backend,
    io: std.Io,
    /// The device the server stamps the events of the changes as.
    device: ids.Id,
    /// The ledger the reads show, when a change just kept has it in memory (`kept_views.zig`); none, it is read.
    given: ?*Loaded = null,

    /// The routes, in `router`; `self` must outlive it.
    pub fn register(self: *ScreenRoutes, router: *web.Router) !void {
        inline for (table) |row| {
            const handler: web.Handler = .{ .context = self, .call = comptime answers.contested(row[2]) };
            const template = guards.prefix ++ "/ledgers/{ledger}" ++ row[1];
            try router.register(.{ .method = row[0], .template = template, .produces = .application_protobuf, .handler = handler });
        }
    }
};

const Call = answers.Call;

/// The routes, by their path under the ledger. The reads are also what a client may name with a change
/// (`kept_views.zig`).
pub const table = [_]struct { http.Method, []const u8, Call }{
    .{ .get, "/statement", statement },
    .{ .get, "/installments", installments },
    .{ .get, "/accounts", accounts },
    .{ .post, "/transactions", launch },
    .{ .get, "/transactions/{transaction}", detail },
    .{ .put, "/transactions/{transaction}", edit },
    .{ .post, "/transactions/{transaction}/reversals", reversal },
    .{ .delete, "/transactions/{transaction}", remove },
    .{ .get, "/chart", chart },
    .{ .post, "/chart/accounts", createAccount },
    .{ .put, "/chart/accounts/{account}", changeAccount },
    .{ .put, "/chart/accounts/{account}/inactive", freezeAccount },
    .{ .delete, "/chart/accounts/{account}", deleteAccount },
    .{ .get, "/projects", projectList },
    .{ .get, "/projects/{project}", projectOne },
    .{ .post, "/projects", createProject },
    .{ .put, "/projects/{project}", changeProject },
    .{ .put, "/projects/{project}/archived", archiveProject },
    .{ .post, "/projects/{project}/items", createItem },
    .{ .put, "/projects/{project}/items/{item}", changeItem },
    .{ .post, "/project-groups", createGroup },
    .{ .get, "/budget", budget },
    .{ .put, "/budget/{year}/cells", budgetCell },
    .{ .post, "/budget/{year}/copy", budgetCopy },
    .{ .delete, "/budget/{year}", budgetClear },
    .{ .get, "/home", home },
    .{ .get, "/evolution", evolution },
    .{ .get, "/evolution/detail", evolutionDetail },
    .{ .get, "/net-worth", netWorth },
    .{ .get, "/net-worth/memory", netWorthMemory },
    .{ .post, "/import/review", importReview },
    .{ .post, "/import/confirm", importConfirm },
    .{ .get, "/import/prefixes", prefixList },
    .{ .post, "/import/prefixes", createPrefix },
    .{ .put, "/import/prefixes/{prefix}", changePrefix },
    .{ .delete, "/import/prefixes/{prefix}", deletePrefix },
    .{ .get, "/conflicts", conflicts },
    .{ .post, "/conflicts/{transaction}/retry", retryConflict },
    .{ .delete, "/conflicts/{transaction}", discardConflict },
    .{ .get, "/closed", closed },
};

fn of(context: ?*anyopaque) *ScreenRoutes {
    return @ptrCast(@alignCast(context));
}

/// The ledger of the route, read in a transaction of its own, for an actor that may `need` it; or the answer that it
/// may not.
const Opened = union(enum) { answer: http.Response, ledger: Begun };
const Loaded = shared.Loaded;
/// A transaction begun and the ledger read in it: whoever takes it ends the unit.
const Begun = struct { unit: backends.Unit, loaded: Loaded };

fn opened(self: *ScreenRoutes, req: *web.WebRequest, need: Need) !Opened {
    return switch (try allowed(req, need)) {
        .answer => |answer| .{ .answer = answer },
        .may => |may| .{ .ledger = try begun(self, req, may, .whole) },
    };
}

/// The ledger whole, or only what a screen shows of it.
const What = union(enum) { whole, part: shared.Part };

fn begun(self: *ScreenRoutes, req: *web.WebRequest, may: May, what: What) !Begun {
    const unit = try self.backend.begin(req.arena, may.actor);
    errdefer unit.abandon();
    return .{ .unit = unit, .loaded = switch (what) {
        .whole => try unit.ledger.load(req.arena, may.ledger),
        .part => |part| try unit.ledger.loadPart(req.arena, may.ledger, part),
    } };
}

/// The ledger of the route, for one that only reads it: the transaction is over and its connection back in the pool
/// before anything is worked out. The route never closes it: one read here goes with the arena of the request, and one
/// lent by the change that has it in memory is still of the others.
const Viewed = union(enum) { answer: http.Response, ledger: *Loaded };

/// Only `part` is read; the ledger lent has it all.
fn partly(self: *ScreenRoutes, req: *web.WebRequest, part: shared.Part) !Viewed {
    if (self.given) |loaded| return .{ .ledger = loaded };
    const own = try req.arena.create(Loaded);
    own.* = switch (try allowed(req, .read)) {
        .answer => |answer| return .{ .answer = answer },
        .may => |may| try finished(try begun(self, req, may, .{ .part = part })),
    };
    return .{ .ledger = own };
}

/// The totals of `year`; with `account`, the transactions of it in the year come too.
fn reported(self: *ScreenRoutes, req: *web.WebRequest, account: ?ids.Id, year: u16) !Viewed {
    return partly(self, req, overview.yearPart(year, account));
}

fn finished(found: Begun) !Loaded {
    errdefer {
        var loaded = found.loaded;
        loaded.replica.deinit();
        found.unit.abandon();
    }
    try found.unit.finish(true);
    return found.loaded;
}

/// The ledger of the route and the actor that may `need` it, with nothing read; or the answer that it may not.
const Allowed = union(enum) { answer: http.Response, may: May };
/// Who may do what the route needs, and in which ledger.
const May = struct { ledger: ids.Id, actor: access.Actor };

fn allowed(req: *web.WebRequest, need: Need) !Allowed {
    const ledger = answers.idParam(req, "ledger") orelse return .{ .answer = http.Response.init(.not_found, "") };
    const actor = (guards.ticketOf(req.http) orelse return .{ .answer = http.Response.init(.unauthorized, "") }).actor;
    if (actor.check(ledger, need)) |refusal| {
        return .{ .answer = try answers.refused(req.arena, refusal, answers.statusOf(refusal, .forbidden)) };
    }
    return .{ .may = .{ .ledger = ledger, .actor = actor } };
}

/// The month of the query; null when it has none, or one out of range.
fn monthOf(req: *const web.WebRequest) ?date.YearMonth {
    const year = std.fmt.parseInt(u16, req.http.parameter("year") orelse return null, 10) catch return null;
    const month = std.fmt.parseInt(u8, req.http.parameter("month") orelse return null, 10) catch return null;
    if (year < 1 or year > 9999 or month < 1 or month > 12) return null;
    return .{ .year = year, .month = month };
}

/// The ids checked of the query: none when it does not say, `error.Invalid` for one that is no id.
fn checkedOf(arena: Allocator, req: *const web.WebRequest) !?[]const ids.Id {
    const text = req.http.parameter("accounts") orelse return null;
    var result: std.ArrayList(ids.Id) = .empty;
    var parts = std.mem.tokenizeScalar(u8, text, ',');
    while (parts.next()) |part| try result.append(arena, ids.parse(part) orelse return error.Invalid);
    return result.items;
}

fn showOf(req: *const web.WebRequest) wire.Show {
    const text = req.http.parameter("show") orelse return .both;
    if (std.mem.eql(u8, text, "realized")) return .realized;
    if (std.mem.eql(u8, text, "planned")) return .planned;
    return .both;
}

/// The refusal of a query without a month, or with one out of range; answered 422.
const no_month = Refusal.validation("screen.month.invalid");

fn statement(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const month = monthOf(req) orelse return answers.refused(req.arena, no_month, .unprocessable_content);
    const checked = checkedOf(req.arena, req) catch |err| switch (err) {
        error.Invalid => return answers.refused(req.arena, Refusal.validation("screen.accounts.invalid"), .unprocessable_content),
        else => return err,
    };
    const loaded = switch (try partly(self, req, entries.statementPart(month))) {
        .answer => |answer| return answer,
        .ledger => |value| value,
    };
    const spec: entries.StatementSpec = .{
        .month = month,
        .show = wire.showOf(showOf(req)),
        .checked = checked,
        .search = req.http.parameter("search") orelse "",
    };
    const use_case: entries.EntriesUseCase = .{ .ledger = &loaded.replica.ledger };
    const shown = try wire.statementOf(req.arena, try use_case.statement(req.arena, spec));
    return try answers.encode(req.arena, .ok, shown);
}

fn installments(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const month = monthOf(req) orelse return answers.refused(req.arena, no_month, .unprocessable_content);
    const loaded = switch (try partly(self, req, entries.installmentsPart(month))) {
        .answer => |answer| return answer,
        .ledger => |value| value,
    };
    const use_case: entries.EntriesUseCase = .{ .ledger = &loaded.replica.ledger };
    const computed = try use_case.installments(req.arena, month, req.http.parameter("search") orelse "");
    return try answers.encode(req.arena, .ok, try wire.installmentsOf(req.arena, computed));
}

fn accounts(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const loaded = switch (try partly(self, req, .{})) {
        .answer => |answer| return answer,
        .ledger => |value| value,
    };
    const use_case: entries.EntriesUseCase = .{ .ledger = &loaded.replica.ledger };
    return try answers.encode(req.arena, .ok, try wire.choicesOf(req.arena, try use_case.choices(req.arena)));
}

fn launch(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const body = answers.decode(wire.Launch, req) orelse return http.Response.init(.bad_request, "");
    const asked = wire.launchFrom(body, ids.random(self.io)) catch {
        return answers.refused(req.arena, Refusal.validation("ledger.change.invalid"), .unprocessable_content);
    };
    var legs: [2]@import("domain/ledger/transaction.zig").Leg = undefined;
    const spec = switch (entries.launched(asked, &legs, .{ .random = self.io })) {
        .done => |value| value,
        .refused => |refusal| return answers.refused(req.arena, refusal, .unprocessable_content),
    };
    return changed(self, req, wire.Launched{ .transaction = asked.id }, .{ .create = spec });
}

fn remove(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const id = answers.idParam(req, "transaction") orelse return http.Response.init(.not_found, "");
    return changed(self, req, wire.Launched{ .transaction = id }, .{ .delete = id });
}

/// The drawer of an entry.
fn detail(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const id = answers.idParam(req, "transaction") orelse return http.Response.init(.not_found, "");
    const loaded = switch (try partly(self, req, drawers.part(id))) {
        .answer => |answer| return answer,
        .ledger => |value| value,
    };
    const found = try drawers.of(req.arena, &loaded.replica.ledger, id) orelse return http.Response.init(.not_found, "");
    return try answers.encode(req.arena, .ok, try entry_wire.entryOf(req.arena, found, loaded.version));
}

/// Salvar of the drawer; refused as a conflict when the entry was read at another version.
fn edit(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const id = answers.idParam(req, "transaction") orelse return http.Response.init(.not_found, "");
    const body = answers.decode(entry_wire.EntryEdit, req) orelse return http.Response.init(.bad_request, "");
    const invalid = Refusal.validation("ledger.change.invalid");
    const sent = entry_wire.editFrom(req.arena, body, id, .{ .random = self.io }) catch |err| switch (err) {
        error.Invalid => return answers.refused(req.arena, invalid, .unprocessable_content),
        else => return err,
    };
    const asked: DrawerAsked = .{ .version = body.version, .source = sent.source, .does = .{ .edit = sent } };
    return changed(self, req, wire.Launched{ .transaction = id }, .{ .drawer = asked });
}

/// Estornar a line of the drawer, or taking a reversal or refund back.
fn reversal(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const id = answers.idParam(req, "transaction") orelse return http.Response.init(.not_found, "");
    const body = answers.decode(entry_wire.EntryReversal, req) orelse return http.Response.init(.bad_request, "");
    return changed(self, req, wire.Launched{ .transaction = id }, .{ .drawer = .{
        .version = body.version,
        .source = .{ .random = self.io },
        .does = .{ .reversal = .{ .id = id, .body = body } },
    } });
}

/// Plano de contas at the end of the day of the query (`day`, days since 1970-01-01; today of the server without it).
fn chart(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const day = dayOf(self, req) orelse return answers.refused(req.arena, no_day, .unprocessable_content);
    const records = @import("application/usecases/records_use_case.zig");
    const loaded = switch (try partly(self, req, records.chartPart(day))) {
        .answer => |answer| return answer,
        .ledger => |value| value,
    };
    const use_case: records.RecordsUseCase = .{ .ledger = &loaded.replica.ledger };
    const computed = try use_case.chart(req.arena, day, req.http.parameter("search") orelse "");
    return try answers.encode(req.arena, .ok, try wire.chartOf(req.arena, computed));
}

/// The day of the query, days since 1970-01-01; today of the server without one; null for one that is no day.
fn dayOf(self: *ScreenRoutes, req: *const web.WebRequest) ?date.Date {
    const ledger_wire = @import("infrastructure/http/wire/ledger_wire.zig");
    const given = req.http.parameter("day") orelse return today(self);
    return ledger_wire.day(std.fmt.parseInt(i32, given, 10) catch return null) catch null;
}

/// The server's today.
fn today(self: *ScreenRoutes) date.Date {
    return date.fromSerial(@intCast(@divFloor(std.Io.Clock.real.now(self.io).toSeconds(), 86_400)));
}

fn createAccount(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const body = answers.decode(wire.AccountSpec, req) orelse return http.Response.init(.bad_request, "");
    const id = ids.random(self.io);
    return changed(self, req, wire.Done{ .id = id }, .{ .account_create = specOf(id, body) });
}

fn changeAccount(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const id = answers.idParam(req, "account") orelse return http.Response.init(.not_found, "");
    const body = answers.decode(wire.AccountSpec, req) orelse return http.Response.init(.bad_request, "");
    return changed(self, req, wire.Done{ .id = id }, .{ .account_change = specOf(id, body) });
}

fn freezeAccount(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const id = answers.idParam(req, "account") orelse return http.Response.init(.not_found, "");
    const body = answers.decode(wire.Inactive, req) orelse return http.Response.init(.bad_request, "");
    return changed(self, req, wire.Done{ .id = id }, .{ .account_freeze = .{ id, body.inactive } });
}

/// `rebase` in the query: where its transactions go.
fn deleteAccount(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const id = answers.idParam(req, "account") orelse return http.Response.init(.not_found, "");
    const given = req.http.parameter("rebase") orelse "";
    const rebase: ?ids.Id = if (given.len == 0) null else ids.parse(given) orelse {
        return answers.refused(req.arena, Refusal.validation("screen.accounts.invalid"), .unprocessable_content);
    };
    return changed(self, req, wire.Done{ .id = id }, .{ .account_delete = .{ .account = id, .rebase = rebase } });
}

fn projectList(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const records = @import("application/usecases/records_use_case.zig");
    const loaded = switch (try partly(self, req, records.projectsPart(null))) {
        .answer => |answer| return answer,
        .ledger => |value| value,
    };
    const use_case: records.RecordsUseCase = .{ .ledger = &loaded.replica.ledger };
    const computed = try use_case.projects(req.arena, req.http.parameter("search") orelse "");
    return try answers.encode(req.arena, .ok, try wire.projectsOf(req.arena, computed));
}

fn projectOne(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const id = answers.idParam(req, "project") orelse return http.Response.init(.not_found, "");
    const records = @import("application/usecases/records_use_case.zig");
    const loaded = switch (try partly(self, req, records.projectsPart(id))) {
        .answer => |answer| return answer,
        .ledger => |value| value,
    };
    const use_case: records.RecordsUseCase = .{ .ledger = &loaded.replica.ledger };
    const computed = try use_case.project(req.arena, id) orelse {
        const missing = @import("domain/projects/project.zig").missing(id);
        return try answers.refused(req.arena, missing, .not_found);
    };
    return try answers.encode(req.arena, .ok, try wire.projectOf(req.arena, computed));
}

fn createProject(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const body = answers.decode(wire.ProjectSpec, req) orelse return http.Response.init(.bad_request, "");
    const id = ids.random(self.io);
    return changed(self, req, wire.Done{ .id = id }, .{ .project_save = .{ .id = id, .name = body.name, .group = body.group } });
}

fn changeProject(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const id = answers.idParam(req, "project") orelse return http.Response.init(.not_found, "");
    const body = answers.decode(wire.ProjectSpec, req) orelse return http.Response.init(.bad_request, "");
    return changed(self, req, wire.Done{ .id = id }, .{ .project_save = .{ .id = id, .name = body.name, .group = body.group } });
}

fn archiveProject(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const id = answers.idParam(req, "project") orelse return http.Response.init(.not_found, "");
    const body = answers.decode(wire.Archive, req) orelse return http.Response.init(.bad_request, "");
    const ledger_wire = @import("infrastructure/http/wire/ledger_wire.zig");
    const day: ?date.Date = if (body.archived) ledger_wire.day(body.day) catch {
        return answers.refused(req.arena, no_day, .unprocessable_content);
    } else null;
    return changed(self, req, wire.Done{ .id = id }, .{ .project_archive = .{ id, day } });
}

fn createItem(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const project = answers.idParam(req, "project") orelse return http.Response.init(.not_found, "");
    const body = answers.decode(wire.ItemSpec, req) orelse return http.Response.init(.bad_request, "");
    const id = ids.random(self.io);
    const spec: @import("domain/projects/item.zig").Spec = .{
        .id = id,
        .project = project,
        .account = body.account orelse @splat(0),
        .description = body.description,
        .expected = .of(body.expected),
    };
    return changed(self, req, wire.Done{ .id = id }, .{ .item_save = .{ .spec = spec, .new = true } });
}

fn changeItem(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const project = answers.idParam(req, "project") orelse return http.Response.init(.not_found, "");
    const id = answers.idParam(req, "item") orelse return http.Response.init(.not_found, "");
    const body = answers.decode(wire.ItemSpec, req) orelse return http.Response.init(.bad_request, "");
    const spec: @import("domain/projects/item.zig").Spec = .{
        .id = id,
        .project = project,
        .account = body.account orelse @splat(0),
        .description = body.description,
        .expected = .of(body.expected),
    };
    return changed(self, req, wire.Done{ .id = id }, .{ .item_save = .{ .spec = spec, .new = false } });
}

fn createGroup(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const body = answers.decode(wire.GroupSpec, req) orelse return http.Response.init(.bad_request, "");
    const id = ids.random(self.io);
    return changed(self, req, wire.Done{ .id = id }, .{ .group_save = .{ id, body.name } });
}

/// Orçamento of the year of the query (that of the day of the query without one).
fn budget(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const day = dayOf(self, req) orelse return answers.refused(req.arena, no_day, .unprocessable_content);
    const shown = reportYear(req, day) orelse return answers.refused(req.arena, no_year, .unprocessable_content);
    const loaded = switch (try partly(self, req, planning.budgetPart(shown))) {
        .answer => |answer| return answer,
        .ledger => |value| value,
    };
    const use_case: planning.PlanningUseCase = .{ .ledger = &loaded.replica.ledger };
    const computed = try use_case.budget(req.arena, shown, req.http.parameter("search") orelse "");
    return try answers.encode(req.arena, .ok, try wire.budgetOf(req.arena, computed));
}

/// The refusal of a year of the query, or of the path, that is not one of the screen; answered 422, as the next.
const no_year = Refusal.validation("screen.year.invalid");
/// The refusal of a `day`, of the query or of what was sent, that is no day.
const no_day = Refusal.validation("screen.day.invalid");

/// A year an Orçamento can be of; null for one that is not.
fn yearOf(text: []const u8) ?u16 {
    const year = std.fmt.parseInt(u16, text, 10) catch return null;
    return if (year >= budgets.year_min and year <= budgets.year_max) year else null;
}

fn yearParam(req: *const web.WebRequest) ?u16 {
    for (req.params) |param| {
        if (std.mem.eql(u8, param.name, "year")) return yearOf(param.value);
    }
    return null;
}

fn budgetCell(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const year = yearParam(req) orelse return answers.refused(req.arena, no_year, .unprocessable_content);
    const body = answers.decode(wire.BudgetCell, req) orelse return http.Response.init(.bad_request, "");
    const cell: planning.Cell = .{
        .year = year,
        .account = body.account,
        .month = std.math.cast(u8, body.month) orelse 0,
        .amount = .of(body.amount),
        .following = body.following,
    };
    return changed(self, req, wire.Done{ .id = body.account }, .{ .budget = .{ .cell = cell } });
}

fn budgetCopy(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const year = yearParam(req) orelse return answers.refused(req.arena, no_year, .unprocessable_content);
    return changed(self, req, wire.Done{}, .{ .budget = .{ .copy = year } });
}

fn budgetClear(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const year = yearParam(req) orelse return answers.refused(req.arena, no_year, .unprocessable_content);
    return changed(self, req, wire.Done{}, .{ .budget = .{ .clear = year } });
}

/// What a write of Orçamento asks: a cell, the year before copied, the year cleared.
const BudgetAsked = union(enum) { cell: planning.Cell, copy: u16, clear: u16 };

/// The whole budget of the year as `asked` makes it, kept by the use case of changes.
fn budgetSaved(use_case: anytype, ledger: anytype, arena: Allocator, asked: BudgetAsked) !?Refusal {
    const computed: planning.PlanningUseCase = .{ .ledger = ledger };
    const whole: budgets.Budget = switch (asked) {
        .cell => |cell| switch (try computed.cell(arena, cell)) {
            .done => |value| value,
            .refused => |refusal| return refusal,
        },
        .copy => |year| try computed.copied(arena, year),
        .clear => |year| .{ .year = year, .items = &.{} },
    };
    return use_case.saveBudget(arena, whole);
}

/// Início: the months up to that of the day of the query (`day`; the server's today without it), `span` of them (1, 3, 6
/// or 12; 6 without it).
fn home(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const span = spanOf(req) orelse return answers.refused(req.arena, Refusal.validation("screen.span.invalid"), .unprocessable_content);
    const day = dayOf(self, req) orelse return answers.refused(req.arena, no_day, .unprocessable_content);
    const loaded = switch (try partly(self, req, overview.homePart(day, span))) {
        .answer => |answer| return answer,
        .ledger => |value| value,
    };
    const use_case: overview.OverviewUseCase = .{ .ledger = &loaded.replica.ledger };
    const computed = try use_case.home(req.arena, day, span);
    return try answers.encode(req.arena, .ok, try report_wire.homeOf(req.arena, computed));
}

fn spanOf(req: *const web.WebRequest) ?u16 {
    const given = req.http.parameter("span") orelse return 6;
    const span = std.fmt.parseInt(u16, given, 10) catch return null;
    return switch (span) {
        1, 3, 6, 12 => span,
        else => null,
    };
}

/// The year of the query; that of `day` without one; null for one that is no year.
fn reportYear(req: *const web.WebRequest, day: date.Date) ?u16 {
    return if (req.http.parameter("year")) |given| yearOf(given) else day.year;
}

/// The column of the query, up to `most`; null for one that is none.
fn columnOf(req: *const web.WebRequest, most: u8) ?u8 {
    const column = std.fmt.parseInt(u8, req.http.parameter("column") orelse return null, 10) catch return null;
    return if (column <= most) column else null;
}

/// The account of the query: none without it, `error.Invalid` for one that is no id.
fn accountOf(req: *const web.WebRequest) error{Invalid}!?ids.Id {
    const given = req.http.parameter("account") orelse return null;
    return ids.parse(given) orelse error.Invalid;
}

fn flagOf(req: *const web.WebRequest, name: []const u8) bool {
    return std.mem.eql(u8, req.http.parameter(name) orelse "", "true");
}

/// Evolução of the year of the query; `planned=true` counts the planned too, `all=true` lists every account.
fn evolution(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const day = dayOf(self, req) orelse return answers.refused(req.arena, no_day, .unprocessable_content);
    const year = reportYear(req, day) orelse return answers.refused(req.arena, no_year, .unprocessable_content);
    const loaded = switch (try reported(self, req, null, year)) {
        .answer => |answer| return answer,
        .ledger => |value| value,
    };
    const use_case: overview.OverviewUseCase = .{ .ledger = &loaded.replica.ledger };
    const spec: overview.Spec = .{
        .year = year,
        .today = day,
        .planned = flagOf(req, "planned"),
        .search = req.http.parameter("search") orelse "",
        .all = flagOf(req, "all"),
    };
    const computed = try use_case.evolution(req.arena, spec);
    return try answers.encode(req.arena, .ok, try report_wire.evolutionOf(req.arena, computed));
}

/// What a value of Evolução is: `account` (none for the result) and `column` (0 to 13).
fn evolutionDetail(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const day = dayOf(self, req) orelse return answers.refused(req.arena, no_day, .unprocessable_content);
    const year = reportYear(req, day) orelse return answers.refused(req.arena, no_year, .unprocessable_content);
    const column = columnOf(req, 13) orelse return answers.refused(req.arena, no_column, .unprocessable_content);
    const account = accountOf(req) catch return answers.refused(req.arena, Refusal.validation("screen.accounts.invalid"), .unprocessable_content);
    const loaded = switch (try reported(self, req, account, year)) {
        .answer => |answer| return answer,
        .ledger => |value| value,
    };
    const use_case: overview.OverviewUseCase = .{ .ledger = &loaded.replica.ledger };
    const planned = flagOf(req, "planned");
    const asked: overview.Asked = .{ .year = year, .account = account, .column = column, .planned = planned, .all = flagOf(req, "all") };
    const computed = try use_case.detail(req.arena, asked, day);
    return try answers.encode(req.arena, .ok, try report_wire.detailOf(req.arena, computed));
}

/// The refusal of a `column` of the query that the report does not have.
const no_column = Refusal.validation("screen.column.invalid");

fn netWorth(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const day = dayOf(self, req) orelse return answers.refused(req.arena, no_day, .unprocessable_content);
    const year = reportYear(req, day) orelse return answers.refused(req.arena, no_year, .unprocessable_content);
    const loaded = switch (try reported(self, req, null, year)) {
        .answer => |answer| return answer,
        .ledger => |value| value,
    };
    const use_case: worth.WorthUseCase = .{ .ledger = &loaded.replica.ledger };
    const computed = try use_case.netWorth(req.arena, year, day, req.http.parameter("search") orelse "");
    return try answers.encode(req.arena, .ok, try report_wire.netWorthOf(req.arena, computed));
}

/// The memória de cálculo of a value of Patrimônio: `account` (none for the net worth) and `column` (0 to 12);
/// `plain=true` as the desktop shows it.
fn netWorthMemory(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const day = dayOf(self, req) orelse return answers.refused(req.arena, no_day, .unprocessable_content);
    const year = reportYear(req, day) orelse return answers.refused(req.arena, no_year, .unprocessable_content);
    const column = columnOf(req, 12) orelse return answers.refused(req.arena, no_column, .unprocessable_content);
    const account = accountOf(req) catch return answers.refused(req.arena, Refusal.validation("screen.accounts.invalid"), .unprocessable_content);
    const loaded = switch (try reported(self, req, account, year)) {
        .answer => |answer| return answer,
        .ledger => |value| value,
    };
    const use_case: worth.WorthUseCase = .{ .ledger = &loaded.replica.ledger };
    const asked: worth.Asked = .{ .year = year, .account = account, .column = column, .plain = flagOf(req, "plain") };
    const computed = try use_case.memory(req.arena, asked);
    return try answers.encode(req.arena, .ok, try report_wire.memoryOf(req.arena, computed));
}

/// The document of the file sent, read only for who may write in the ledger; or the answer that it can't be.
/// An ordinary request on a thread of the shared pool: only the reading of the file holds it, with no connection of the
/// database (measured on 24/12/2026: 1.5 s for a CSV of 10 MiB), so it has no limit of threads of its own
/// (`docs/features/importacao.md`).
const Read = union(enum) { answer: http.Response, document: struct { may: May, asked: ImportAsked } };

fn readFile(req: *web.WebRequest) !Read {
    const may = switch (try allowed(req, .write)) {
        .answer => |answer| return .{ .answer = answer },
        .may => |value| value,
    };
    const file = answers.decode(import_wire.ImportFile, req) orelse return .{ .answer = http.Response.init(.bad_request, "") };
    const reader = @import("infrastructure/importing/reader.zig");
    const password: ?[]u8 = if (file.password.len == 0) null else try req.arena.dupe(u8, file.password);
    return switch (try reader.read(req.arena, file.bytes, password)) {
        .done => |document| .{ .document = .{ .may = may, .asked = .{ .file = file, .document = document } } },
        .refused => |refusal| .{ .answer = try answers.refused(req.arena, refusal, .unprocessable_content) },
    };
}

/// Importação: the document of the file against the account asked (the most likely without one), with the choices made.
fn importReview(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const read = switch (try readFile(req)) {
        .answer => |answer| return answer,
        .document => |value| value,
    };
    const sent = read.asked;
    var loaded = try finished(try begun(self, req, read.may, .whole));
    defer loaded.replica.deinit();
    const use_case: reviewing.ReviewUseCase = .{ .ledger = &loaded.replica.ledger };
    const choices = try import_wire.choicesFrom(req.arena, sent.file);
    const computed = switch (try use_case.review(req.arena, sent.document, sent.file.account, choices)) {
        .done => |value| value,
        .refused => |refusal| return try answers.refused(req.arena, refusal, .unprocessable_content),
    };
    return try answers.encode(req.arena, .ok, try import_wire.reviewOf(req.arena, computed));
}

/// Importar: the lines chosen of the file, all or none; the account they went into.
fn importConfirm(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const read = switch (try readFile(req)) {
        .answer => |answer| return answer,
        .document => |value| value,
    };
    return changed(self, req, wire.Done{}, .{ .import_lines = read.asked });
}

/// A file to import: what was read of it, and the message it came in, with the account and the choices.
const ImportAsked = struct { document: @import("domain/importing/document.zig").Document, file: import_wire.ImportFile };

/// Prefixos of Importação: those with the search of the query.
fn prefixList(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const importing = @import("application/usecases/importing_use_case.zig");
    const loaded = switch (try partly(self, req, importing.part)) {
        .answer => |answer| return answer,
        .ledger => |value| value,
    };
    const use_case: importing.ImportingUseCase = .{ .ledger = &loaded.replica.ledger };
    const computed = try use_case.prefixes(req.arena, req.http.parameter("search") orelse "");
    return try answers.encode(req.arena, .ok, try import_wire.prefixesOf(req.arena, computed));
}

fn createPrefix(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const body = answers.decode(import_wire.ImportPrefixSpec, req) orelse return http.Response.init(.bad_request, "");
    const id = ids.random(self.io);
    return changed(self, req, wire.Done{ .id = id }, .{ .prefix = .{ .create = import_wire.prefixFrom(id, body) } });
}

fn changePrefix(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const id = answers.idParam(req, "prefix") orelse return http.Response.init(.not_found, "");
    const body = answers.decode(import_wire.ImportPrefixSpec, req) orelse return http.Response.init(.bad_request, "");
    return changed(self, req, wire.Done{ .id = id }, .{ .prefix = .{ .change = import_wire.prefixFrom(id, body) } });
}

fn deletePrefix(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const id = answers.idParam(req, "prefix") orelse return http.Response.init(.not_found, "");
    return changed(self, req, wire.Done{ .id = id }, .{ .prefix = .{ .delete = id } });
}

/// What is asked of a prefix of the import.
const PrefixAsked = union(enum) {
    create: @import("domain/importing/rule.zig").Spec,
    change: @import("domain/importing/rule.zig").Spec,
    delete: ids.Id,
};

fn prefixSaved(use_case: anytype, arena: Allocator, asked: PrefixAsked) !?Refusal {
    return switch (asked) {
        .create => |spec| use_case.saveRule(arena, spec, true),
        .change => |spec| use_case.saveRule(arena, spec, false),
        .delete => |id| use_case.deleteRule(arena, id),
    };
}

/// The lines chosen written by the use case of changes; "Linha N" in the refusal of one of them.
fn importSaved(use_case: anytype, ledger: anytype, arena: Allocator, asked: ImportAsked, io: std.Io) !?Refusal {
    const computed: reviewing.ReviewUseCase = .{ .ledger = ledger };
    const choices = try import_wire.choicesFrom(arena, asked.file);
    const found = switch (try computed.review(arena, asked.document, asked.file.account, choices)) {
        .done => |value| value,
        .refused => |refusal| return refusal,
    };
    const spec = try reviewing.specOf(arena, found, asked.file.accept_difference, .{ .random = io });
    const refused = try use_case.importLines(arena, spec) orelse return null;
    const index = refused.index orelse return refused.refusal;
    return refused.refusal.with("line", .{ .plain = @intCast(index + 1) });
}

/// Conflitos: the transactions held in the queue.
fn conflicts(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const loaded = switch (try partly(self, req, .{})) {
        .answer => |answer| return answer,
        .ledger => |value| value,
    };
    const use_case: reviewing.ReviewUseCase = .{ .ledger = &loaded.replica.ledger };
    const held = try use_case.held(req.arena, loaded.replica.held.all());
    return try answers.encode(req.arena, .ok, try import_wire.conflictsOf(req.arena, held));
}

/// Writes a transaction held again, as it was.
fn retryConflict(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const id = answers.idParam(req, "transaction") orelse return http.Response.init(.not_found, "");
    return changed(self, req, wire.Done{ .id = id }, .{ .retry = id });
}

/// Takes a transaction held out of the queue.
fn discardConflict(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const id = answers.idParam(req, "transaction") orelse return http.Response.init(.not_found, "");
    return changed(self, req, wire.Done{ .id = id }, .{ .discard = id });
}

/// The month closed, for the foot of the menu.
fn closed(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const loaded = switch (try partly(self, req, .{})) {
        .answer => |answer| return answer,
        .ledger => |value| value,
    };
    const month = loaded.replica.ledger.closed orelse return answers.encode(req.arena, .ok, wire.Closed{});
    return try answers.encode(req.arena, .ok, wire.Closed{ .month = month.month, .year = month.year });
}

fn specOf(id: ids.Id, body: wire.AccountSpec) @import("domain/ledger/chart_edit.zig").CreateSpec {
    return .{ .id = id, .name = body.name, .type = @fromBackingInt(@intCast(@backingInt(body.type))), .parent = body.parent };
}

/// What a write asks of the use case of changes.
const Asked = union(enum) {
    create: @import("domain/ledger/create.zig").CreateSpec,
    delete: ids.Id,
    account_create: @import("domain/ledger/chart_edit.zig").CreateSpec,
    account_change: @import("domain/ledger/chart_edit.zig").UpdateSpec,
    account_freeze: struct { ids.Id, bool },
    account_delete: @import("domain/ledger/removal.zig").Deletion,
    project_save: struct { id: ids.Id, name: []const u8, group: ?ids.Id },
    project_archive: struct { ids.Id, ?date.Date },
    group_save: struct { ids.Id, []const u8 },
    item_save: struct { spec: @import("domain/projects/item.zig").Spec, new: bool },
    budget: BudgetAsked,
    import_lines: ImportAsked,
    prefix: PrefixAsked,
    retry: ids.Id,
    discard: ids.Id,
    drawer: DrawerAsked,
};

/// Does what was asked on the ledger and keeps it; `done` is the answer when it was kept, with the views the client named.
fn changed(self: *ScreenRoutes, req: *web.WebRequest, done: anytype, asked: Asked) !http.Response {
    const found = switch (try opened(self, req, .write)) {
        .answer => |answer| return answer,
        .ledger => |value| value,
    };
    errdefer found.unit.abandon();
    var loaded = found.loaded;
    defer loaded.replica.deinit();
    var book: Book = .{ .replica = &loaded.replica, .io = self.io, .device = self.device, .arena = req.arena };
    const ChangeUseCase = @import("application/usecases/change_use_case.zig").ChangeUseCase;
    const use_case: ChangeUseCase = .{ .book = book.port() };
    const refused = switch (asked) {
        .create => |spec| try use_case.createTransaction(req.arena, spec),
        .delete => |id| try use_case.deleteTransaction(req.arena, id),
        .drawer => |spec| try drawn(use_case, &loaded, req.arena, spec),
        .account_create => |spec| try use_case.createAccount(req.arena, spec),
        .account_change => |spec| try use_case.changeAccount(req.arena, spec),
        .account_freeze => |spec| try use_case.freezeAccount(req.arena, spec[0], spec[1]),
        .account_delete => |spec| try use_case.deleteAccount(req.arena, spec),
        .project_save => |spec| try use_case.saveProject(req.arena, spec.id, spec.name, spec.group),
        .project_archive => |spec| try use_case.archiveProject(req.arena, spec[0], spec[1]),
        .group_save => |spec| try use_case.saveGroup(req.arena, spec[0], spec[1]),
        .item_save => |given| try use_case.saveItem(req.arena, given.spec, given.new),
        .budget => |spec| try budgetSaved(use_case, &loaded.replica.ledger, req.arena, spec),
        .import_lines => |spec| try importSaved(use_case, &loaded.replica.ledger, req.arena, spec, self.io),
        .prefix => |given| try prefixSaved(use_case, req.arena, given),
        .retry => |id| try retried(use_case, &loaded.replica, req.arena, id),
        .discard => |id| try use_case.discard(req.arena, id),
    };
    if (refused) |refusal| {
        return concluded(found.unit, try answers.refused(req.arena, refusal, answers.statusOf(refusal, .unprocessable_content)), false);
    }
    loaded.version = try found.unit.ledger.keep(req.arena, &loaded.replica, book.written.items, loaded.version);
    const plain = try concluded(found.unit, try answers.encode(req.arena, .ok, done), true);

    const views = @import("infrastructure/http/server/kept_views.zig");
    return views.answer(self.*, req, &loaded, done, plain);
}

/// Tries again a transaction held in the queue of conflicts.
fn retried(use_case: anytype, replica: *const replicas.Replica, arena: Allocator, id: ids.Id) !?Refusal {
    const held = replica.held.find(id) orelse return decided(&replica.ledger, id);
    return use_case.retry(arena, held.*);
}

/// One no longer held was decided meanwhile: written, there is nothing left to do; discarded, it is gone.
fn decided(ledger: anytype, id: ids.Id) ?Refusal {
    if (ledger.transactions.find(id) != null) return null;
    return Refusal.notFound("transaction.not_found").with("id", .{ .id = id });
}

/// What the drawer asks, over the version of the ledger it read.
const DrawerAsked = struct { version: u64, source: ids.Source, does: union(enum) { edit: drawers.Edit, reversal: Undoing } };

fn drawn(use_case: anytype, loaded: *Loaded, arena: Allocator, asked: DrawerAsked) !?Refusal {
    if (asked.version != loaded.version) return error.Conflict;
    const ledger = &loaded.replica.ledger;
    return switch (asked.does) {
        .edit => |sent| switch (try drawers.edited(arena, ledger, sent)) {
            .done => |spec| try use_case.changeTransaction(arena, spec),
            .refused => |refusal| refusal,
        },
        .reversal => |undone| try reversed(use_case, ledger, arena, .{ .source = asked.source, .what = undone }),
    };
}

/// What the drawer asks to reverse, or to take back, as the ledger's spec.
fn reversed(use_case: anytype, ledger: anytype, arena: Allocator, sent: struct { source: ids.Source, what: Undoing }) !?Refusal {
    const source, const asked = .{ sent.source, sent.what };
    const lines = @import("domain/ledger/lines.zig");
    const ledger_wire = @import("infrastructure/http/wire/ledger_wire.zig");
    const found = ledger.transactions.find(asked.id) orelse return @import("domain/ledger/create.zig").missing(asked.id);
    const invalid = Refusal.validation("ledger.change.invalid");
    if (asked.body.undo) {
        const list = try lines.of(arena, found.*, .undoing);
        if (asked.body.number >= list.len) return invalid;
        return use_case.reverseTransaction(arena, try drawers.undoing(arena, found, list[asked.body.number], source));
    }
    const day: @import("domain/ledger/reversal.zig").Day = .{
        .installment = std.math.cast(u16, asked.body.number) orelse return invalid,
        .day = ledger_wire.day(asked.body.day) catch return invalid,
    };
    return use_case.reverseTransaction(arena, try drawers.reversing(arena, found, day, source));
}

/// A reversal to make, or one to take back (`body.undo`), in the transaction `id`.
const Undoing = struct { id: ids.Id, body: entry_wire.EntryReversal };

/// The ledger read for the request, as the port of the use case of changes: what it writes is stamped as events of the
/// server and applied, as a change a client sends (`replication_use_case.change`), and kept for `SharedLedger.keep`.
const Book = struct {
    replica: *replicas.Replica,
    io: std.Io,
    device: ids.Id,
    arena: Allocator,
    written: std.ArrayList(events.Payload) = .empty,

    fn port(self: *Book) @import("application/ports/ledger_book.zig").LedgerBook {
        return .{ .context = self, .replica_fn = replicaOf, .write_fn = writeOf };
    }

    fn replicaOf(context: *anyopaque) *const replicas.Replica {
        const self: *Book = @ptrCast(@alignCast(context));
        return self.replica;
    }

    /// The use case decided by the same rules the replication checks again: a refusal here is a fault of the server.
    // coverage: off
    fn writeOf(context: *anyopaque, scratch: Allocator, payloads: []const events.Payload) anyerror!?Refusal {
        const self: *Book = @ptrCast(@alignCast(context));
        const replication = @import("application/usecases/replication_use_case.zig");
        if (try replication.change(self.io, scratch, self.replica, self.device, payloads)) |_| return error.Refused;
        try self.written.appendSlice(self.arena, payloads);
        return null;
    }
};

/// `response`, once the transaction ends: committed when `commit`. A commit that fails is an error, never `response`.
fn concluded(unit: backends.Unit, response: http.Response, commit: bool) !http.Response {
    try unit.finish(commit);
    return response;
}
