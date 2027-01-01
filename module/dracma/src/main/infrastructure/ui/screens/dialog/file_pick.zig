//! The dialog that chooses the file to import: the folders and the PDF and CSV files of one folder, from that of the
//! downloads; a folder opens, `..` goes up, a file is taken. The folder is read when it opens or changes, on the
//! thread of the window: it is of this device.
//!
//! The interface of `screens/dialog/file_pick/`, for the rest of `screens/`.
const types = @import("infrastructure/ui/screens/dialog/file_pick/types.zig");
pub const FilePick = types.FilePick;
