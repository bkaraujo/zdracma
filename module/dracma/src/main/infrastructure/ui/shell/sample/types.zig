//! The types of `shell/sample`.
const std = @import("std");

const date = @import("commons/time.zig").date;
const kind = @import("domain/ledger.zig").kind;
const model = @import("domain/ledger.zig").transaction;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const messages = @import("domain/shared.zig").messages;

/// The ledger does not take the example: it has transactions, a month to fill is closed, or a change was refused.
pub const Error = error{Refused};

/// The accounts of the example, as the rest of the file names them until each has its id.
pub const Key = enum {
    banks,
    nubank,
    itau,
    wallet,
    investments,
    broker,
    cards,
    card,
    work,
    salary,
    yields,
    housing,
    rent,
    condo,
    power,
    food,
    market,
    restaurants,
    transport,
    fuel,
    rides,
    health,
    pharmacy,
    insurance,
    leisure,
    streaming,
    travel,
    education,
    courses,
    home,
    appliances,
};

/// What an account goes under: the root of a type, or another account of the example, which comes before it.
const Parent = union(enum) { root: kind.Type, key: Key };

/// An account to create; `closing` and `due` are days of the month, of a card.
pub const Entry = struct { key: Key, parent: Parent, type: kind.Type, name: []const u8, closing: ?u8 = null, due: ?u8 = null };

/// One movement of every month: on `day`, `cents` (plus `step` times a number of 0 to 4 that changes by month).
pub const Monthly = struct { name: []const u8, day: u8, from: Key, to: Key, cents: i64, step: i64 = 0 };

/// A purchase on the card in installments, `back` months ago, on an item of a project or not.
pub const Purchase = struct { name: []const u8, back: i32, day: u8, to: Key, cents: i64, installments: u16, item: ?Shelf = null };

/// A project to create; `group` is its place in `group_names`.
const Planning = struct { name: []const u8, group: usize };

/// The projects of the example; `written` archives the last one.
pub const project_plans = [_]Planning{
    .{ .name = messages.text("shell.sample.project.kitchen"), .group = 0 },
    .{ .name = messages.text("shell.sample.project.vacation"), .group = 1 },
    .{ .name = messages.text("shell.sample.project.office"), .group = 0 },
};

/// The items of the projects, as the rest of the file names them until each has its id.
pub const Shelf = enum { fridge, stove, cabinets, tickets, lodging, notebook };

/// An item to create: `project` is its place in `project_plans`, `to` its account, `cents` what it is expected to cost.
pub const Thing = struct { project: usize, name: []const u8, to: Key, cents: i64 };

/// The ids the projects, in the order of `project_plans`, and the items got.
pub const Shelves = struct { projects: [project_plans.len]Id, items: std.enums.EnumArray(Shelf, Id) };

/// What is planned each month of the year, in cents.
pub const Planned = struct { key: Key, cents: i64 };

/// A transaction to write; `plan` is how many installments it is paid in, null when it is not.
pub const Payment = struct { name: []const u8, day: date.Date, realized: bool, legs: []const model.Leg, plan: ?u16 = null };

/// The ids of what was already created, for a purchase to point to: the accounts, and the projects and their items.
pub const Found = struct { found: *const std.enums.EnumArray(Key, Id), shelves: *const Shelves };
