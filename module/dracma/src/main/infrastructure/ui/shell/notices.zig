//! What a change of the book was, in a few words, for the notice (toast) that shows it was done.
const std = @import("std");

const events = @import("domain/replication/event.zig");

/// The words of the last change; empty when it needs no notice (the ledger made, a transaction held).
pub const Notice = struct {
    buffer: [80]u8 = undefined,
    len: u8 = 0,

    pub fn set(self: *Notice, line: []const u8) void {
        const size = @min(line.len, self.buffer.len);
        @memcpy(self.buffer[0..size], line[0..size]);
        self.len = @intCast(size);
    }

    pub fn text(self: *const Notice) []const u8 {
        return self.buffer[0..self.len];
    }

    /// The notice of one change: of its transactions when it wrote any (more than one is an import), else of its
    /// first event.
    pub fn of(payloads: []const events.Payload) error{NoSpaceLeft}!Notice {
        var notice: Notice = .{};
        var written: usize = 0;
        for (payloads) |payload| written += @intFromBool(payload == .transaction_written);
        if (written > 1) {
            const line = try std.fmt.bufPrint(&notice.buffer, "{d} lançamentos importados", .{written});
            notice.len = @intCast(line.len);
        } else if (written == 1) {
            notice.set("Lançamento salvo");
        } else if (payloads.len > 0) {
            try notice.said(payloads[0]);
        }
        return notice;
    }

    fn said(self: *Notice, payload: events.Payload) error{NoSpaceLeft}!void {
        switch (payload) {
            .account_frozen => |frozen| self.set(if (frozen.inactive) "Conta inativada" else "Conta reativada"),
            .project_archived => |archived| self.set(if (archived.on != null) "Projeto arquivado" else "Projeto reaberto"),
            .ledger_closed => |closing| try self.closed(closing.period),
            else => self.set(fixed.get(payload)),
        }
    }

    fn closed(self: *Notice, period: anytype) error{NoSpaceLeft}!void {
        const month = period orelse return self.set("Posição reaberta");
        const line = try std.fmt.bufPrint(&self.buffer, "Posição fechada até {d:0>2}/{d}", .{ month.month, month.year });
        self.len = @intCast(line.len);
    }
};

const fixed = std.enums.EnumArray(std.meta.Tag(events.Payload), []const u8).init(.{
    .ledger_created = "",
    .account_created = "Conta criada",
    .account_changed = "Conta alterada",
    .account_frozen = "",
    .account_deleted = "Conta excluída",
    .transaction_written = "Lançamento salvo",
    .transaction_deleted = "Lançamento excluído",
    .conflict_discarded = "Lançamento descartado",
    .ledger_closed = "",
    .budget_saved = "Orçamento salvo",
    .project_saved = "Projeto salvo",
    .project_deleted = "Projeto excluído",
    .group_saved = "Grupo salvo",
    .group_deleted = "Grupo excluído",
    .item_saved = "Item salvo",
    .item_deleted = "Item excluído",
    .rule_saved = "Regra salva",
    .rule_deleted = "Regra excluída",
    .project_archived = "",
    .transaction_held = "",
});
