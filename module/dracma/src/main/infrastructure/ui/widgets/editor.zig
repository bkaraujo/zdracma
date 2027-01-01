//! The text of a field and where the caret is, edited without a window: moves by character (UTF-8 aware) or word,
//! selection between `anchor` and `cursor`, insert, delete. The field widget feeds it the keys; tests drive it directly.
//!
//! The interface of `widgets/editor/`, read as `widgets.editor`.
const editor = @import("infrastructure/ui/widgets/editor/editor.zig");
pub const following = editor.following;
pub const previous = editor.previous;
pub const wordAfter = editor.wordAfter;
pub const wordBefore = editor.wordBefore;
const types = @import("infrastructure/ui/widgets/editor/types.zig");
pub const Editor = types.Editor;
