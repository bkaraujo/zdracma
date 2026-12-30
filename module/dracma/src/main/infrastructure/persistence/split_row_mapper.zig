//! A leg of a transaction and a row of `transaction_split`. The amount is signed in the row (positive comes in) and
//! positive in the leg, with its direction.
const std = @import("std");
const Allocator = std.mem.Allocator;

const executors = @import("commons/persistence/repository/executor.zig");
const model = @import("domain/ledger/transaction.zig");
const ids = @import("domain/shared/id.zig");
const money = @import("domain/shared/money.zig");
const texts = @import("infrastructure/persistence/cell_text.zig");
const tables = @import("infrastructure/persistence/transaction_table.zig").Split;

/// A row: the leg, the transaction it is of and its place there.
pub const Split = struct { transaction: ids.Id, position: u16, leg: model.Leg };

/// The columns of a row, in the order `map` reads the cells and `values` gives the parameters.
pub const columns = [_][]const u8{
    tables.id,
    tables.transaction,
    tables.account,
    tables.position,
    tables.amount,
    tables.installment,
    tables.due,
    tables.realized,
    tables.reversal,
    tables.memo,
    tables.item,
    tables.created,
    tables.updated,
};

/// A row read, one cell for each of `columns`.
pub const Cells = [columns.len]executors.Cell;
/// A row to write, one parameter for each of `columns`.
pub const Params = [columns.len]executors.Param;

/// `BadRow`: a cell that is missing or that does not read as its column.
pub const Error = error{BadRow} || Allocator.Error;

/// The kind of a leg by the number the reversal column keeps.
const kinds = [_]model.LegKind{ .purchase, .reversal, .refund };

/// The memo is copied into `arena`.
pub fn map(arena: Allocator, cells: Cells) Error!Split {
    const signed = try texts.cents(try required(cells[4]));
    const reversal = try texts.whole(u8, try required(cells[8]));
    if (reversal >= kinds.len) return error.BadRow;
    return .{
        .transaction = try identifier(cells[1]),
        .position = try texts.whole(u16, try required(cells[3])),
        .leg = .{
            .id = try identifier(cells[0]),
            .account = try identifier(cells[2]),
            .direction = if (signed < 0) .outgoing else .incoming,
            .amount = .of(@intCast(@abs(signed))),
            .installment = if (cells[5]) |cell| try texts.whole(u16, cell) else null,
            .due = if (cells[6]) |cell| try texts.keptDay(cell) else null,
            .realized = std.mem.eql(u8, try required(cells[7]), "1"),
            .kind = kinds[reversal],
            .memo = if (cells[9]) |cell| try arena.dupe(u8, cell) else null,
            .item = if (cells[10]) |cell| (ids.parse(cell) orelse return error.BadRow) else null,
        },
    };
}

/// Every column as text; the times are the server's `now`. A written leg has its mark (`marks.zig`): one without is
/// realized, the default of the column.
pub fn values(arena: Allocator, split: Split) Allocator.Error!Params {
    const leg = split.leg;
    const signed: i64 = if (leg.direction == .incoming) leg.amount.cents else -leg.amount.cents;
    return .{
        try text(arena, leg.id),
        try text(arena, split.transaction),
        try text(arena, leg.account),
        try std.fmt.allocPrint(arena, "{d}", .{split.position}),
        try texts.centsText(arena, signed),
        if (leg.installment) |number| try std.fmt.allocPrint(arena, "{d}", .{number}) else null,
        if (leg.due) |due| try texts.dayText(arena, due) else null,
        if (leg.realized orelse true) "1" else "0",
        switch (leg.kind) {
            .purchase => "0",
            .reversal => "1",
            .refund => "2",
        },
        leg.memo,
        if (leg.item) |item| try text(arena, item) else null,
        "now",
        "now",
    };
}

fn text(arena: Allocator, id: ids.Id) Allocator.Error![]const u8 {
    var buffer: [36]u8 = undefined;
    return arena.dupe(u8, ids.text(id, &buffer));
}

fn identifier(cell: executors.Cell) error{BadRow}!ids.Id {
    return ids.parse(try required(cell)) orelse error.BadRow;
}

fn required(cell: executors.Cell) error{BadRow}![]const u8 {
    return cell orelse error.BadRow;
}
