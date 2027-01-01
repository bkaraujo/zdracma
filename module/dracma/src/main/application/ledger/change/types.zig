//! The types of `ledger/change`. The functions are in the other files of the directory; a type names the ones that are
//! its methods.
const std = @import("std");

const LedgerBook = @import("application/ledger/book.zig").LedgerBook;
const change_use_case = @import("application/ledger/change/change_use_case.zig");
const events = @import("domain/replication.zig").event;

/// Which event a change writes.
pub const Tag = std.meta.Tag(events.Payload);

/// Every change goes through `book`, which has the ledger they are decided on.
pub const ChangeUseCase = struct {
    book: LedgerBook,

    pub const createAccount = change_use_case.createAccount;
    pub const changeAccount = change_use_case.changeAccount;
    pub const freezeAccount = change_use_case.freezeAccount;
    pub const deleteAccount = change_use_case.deleteAccount;
    pub const createTransaction = change_use_case.createTransaction;
    pub const changeTransaction = change_use_case.changeTransaction;
    pub const reverseTransaction = change_use_case.reverseTransaction;
    pub const saveBudget = change_use_case.saveBudget;
    pub const saveProject = change_use_case.saveProject;
    pub const saveGroup = change_use_case.saveGroup;
    pub const archiveProject = change_use_case.archiveProject;
    pub const saveItem = change_use_case.saveItem;
    pub const enter = change_use_case.enter;
    pub const importLines = change_use_case.importLines;
    pub const saveRule = change_use_case.saveRule;
    pub const deleteRule = change_use_case.deleteRule;
    pub const discard = change_use_case.discard;
    pub const retry = change_use_case.retry;
    pub const deleteTransaction = change_use_case.deleteTransaction;
    pub const close = change_use_case.close;
};
