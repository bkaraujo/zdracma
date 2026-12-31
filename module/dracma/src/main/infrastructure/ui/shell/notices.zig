//! What a change of the book was, in a few words, for the notice (toast) that shows it was done.
const std = @import("std");

const i18n = @import("commons/i18n.zig");
const events = @import("domain/replication/event.zig");
const messages = @import("domain/shared/messages.zig");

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
    pub fn of(payloads: []const events.Payload) std.Io.Writer.Error!Notice {
        var notice: Notice = .{};
        var written: usize = 0;
        for (payloads) |payload| written += @intFromBool(payload == .transaction_written);
        if (written > 1) {
            try notice.fill("shell.notice.imported", &.{.{ .name = "count", .value = .{ .plain = @intCast(written) } }});
        } else if (written == 1) {
            notice.set(messages.text("shell.notice.transaction.saved"));
        } else if (payloads.len > 0) {
            try notice.said(payloads[0]);
        }
        return notice;
    }

    fn said(self: *Notice, payload: events.Payload) std.Io.Writer.Error!void {
        switch (payload) {
            .account_frozen => |frozen| self.set(if (frozen.inactive)
                messages.text("shell.notice.account.inactivated")
            else
                messages.text("shell.notice.account.reactivated")),
            .project_archived => |archived| self.set(if (archived.on != null)
                messages.text("shell.notice.project.archived")
            else
                messages.text("shell.notice.project.reopened")),
            .ledger_closed => |closing| try self.closed(closing.period),
            else => self.set(fixed.get(payload)),
        }
    }

    fn closed(self: *Notice, period: anytype) std.Io.Writer.Error!void {
        const month = period orelse return self.set(messages.text("shell.notice.reopened"));
        const until = [_]i18n.Arg{
            .{ .name = "month", .value = .{ .code = month.month } },
            .{ .name = "year", .value = .{ .plain = month.year } },
        };
        try self.fill("shell.notice.closed", &until);
    }

    fn fill(self: *Notice, comptime key: []const u8, args: []const i18n.Arg) std.Io.Writer.Error!void {
        var out: std.Io.Writer = .fixed(&self.buffer);
        try i18n.fill(&out, messages.portuguese, messages.text(key), args);
        self.len = @intCast(out.end);
    }
};

/// The words of the changes that always say the same. Empty for those without a notice and for those whose words
/// depend on the event, which `Notice.said` writes.
const fixed = std.enums.EnumArray(std.meta.Tag(events.Payload), []const u8).init(.{
    .ledger_created = "",
    .account_created = messages.text("shell.notice.account.created"),
    .account_changed = messages.text("shell.notice.account.changed"),
    .account_frozen = "",
    .account_deleted = messages.text("shell.notice.account.deleted"),
    .transaction_written = messages.text("shell.notice.transaction.saved"),
    .transaction_deleted = messages.text("shell.notice.transaction.deleted"),
    .conflict_discarded = messages.text("shell.notice.transaction.discarded"),
    .ledger_closed = "",
    .budget_saved = messages.text("shell.notice.budget.saved"),
    .project_saved = messages.text("shell.notice.project.saved"),
    .project_deleted = messages.text("shell.notice.project.deleted"),
    .group_saved = messages.text("shell.notice.group.saved"),
    .group_deleted = messages.text("shell.notice.group.deleted"),
    .item_saved = messages.text("shell.notice.item.saved"),
    .item_deleted = messages.text("shell.notice.item.deleted"),
    .rule_saved = messages.text("shell.notice.rule.changed"),
    .rule_deleted = messages.text("shell.notice.rule.deleted"),
    .project_archived = "",
    .transaction_held = "",
});
