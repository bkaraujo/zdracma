//! The methods of `Library`.
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const types = @import("infrastructure/ui/shell/book/types.zig");
const Book = types.Book;
const Library = types.Library;

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.ui.shell.book";

pub fn open(self: Library, id: Id) !Book {
    const logger = @import("commons/logger.zig");
    logger.trace(module_name, "book attaching", .{});
    const replica = try (self.reads orelse self.store).load(self.gpa, id);
    logger.debug(module_name, "book attached", .{});

    const books = @import("infrastructure/ui/shell/book/book.zig");
    return books.fromStore(self.gpa, self.io, self.store, replica);
}
