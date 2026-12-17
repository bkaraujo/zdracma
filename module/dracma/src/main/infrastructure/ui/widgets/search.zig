//! The search box of the screens: a text field where Escape, while it has the keyboard, takes the key and clears the
//! text, ending the search.
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const editors = @import("infrastructure/ui/widgets/editor.zig");
const fields = @import("infrastructure/ui/widgets/field.zig");

pub fn search(ui: *Ui, theme: *const themes.Theme, key: uis.Key, editor: *editors.Editor, placeholder: []const u8) !fields.Result {
    var result = try fields.field(ui, theme, key, editor, .{ .placeholder = placeholder });
    if (result.focused) result.changed = cancel(ui, editor) or result.changed;
    return result;
}

/// Escape: takes the key and clears the text; true when the key was there.
fn cancel(ui: *Ui, editor: *editors.Editor) bool {
    const keys = &ui.input.keys;
    for (keys.items, 0..) |press, index| {
        if (press.key != .escape) continue;
        _ = keys.orderedRemove(index);
        editor.clear();
        return true;
    }
    return false;
}
