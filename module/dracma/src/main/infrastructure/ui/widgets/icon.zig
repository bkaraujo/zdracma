//! Buttons of one icon drawn in lines, for the tools of a table's row: a green "+" to add, a pencil to edit, a
//! padlock closed (to inactivate) or open (to reactivate), a red trash can to delete, two links of a chain to link, a
//! bent arrow back to reverse, and an "x" to close. A click, or Enter or Space while focused, acts.
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;

/// What the button does, which gives its drawing (`strokesOf`) and its color (`colorOf`).
pub const Icon = enum { add, edit, lock, unlock, delete, link, reverse, close };

/// A stroke from one point to another, each a fraction of the button's side.
const Stroke = [2][2]f32;

/// True when it was pressed.
pub fn button(ui: *Ui, theme: *const themes.Theme, key: uis.Key, icon: Icon) !bool {
    const side: uis.Size = .{ .fixed = ui.px(theme.row - 6) };
    _ = try ui.leaf(key, .{ .width = side, .height = side });
    const state = try ui.interact(.{ .focusable = true });
    const clear: uis.Color = .{ .r = 0, .g = 0, .b = 0, .a = 0 };

    const buttons = @import("infrastructure/ui/widgets/button.zig");
    const fill = buttons.shade(theme, state, clear);
    if (fill.a > 0) try ui.paint(.{ .fill = .{ .color = fill, .radius = theme.radius } });
    if (state.focused) try ui.paint(.{ .border = .{ .color = theme.palette.focus, .width = buttons.ring(ui, 2), .radius = theme.radius } });
    const color = colorOf(theme, icon);
    const width = buttons.ring(ui, 2);
    for (strokesOf(icon)) |stroke| try ui.paint(.{ .segment = .{ .from = stroke[0], .to = stroke[1], .width = width, .color = color } });
    return buttons.activated(ui, state);
}

fn colorOf(theme: *const themes.Theme, icon: Icon) uis.Color {
    return switch (icon) {
        .add => theme.palette.positive,
        .delete => theme.palette.negative,
        .edit, .lock, .unlock, .close => theme.palette.text,
        .link, .reverse => theme.palette.muted,
    };
}

pub fn strokesOf(icon: Icon) []const Stroke {
    return switch (icon) {
        .add => &add,
        .edit => &pencil,
        .lock => &lock,
        .unlock => &unlock,
        .delete => &trash,
        .link => &chain,
        .reverse => &back,
        .close => &cross,
    };
}

/// A plus sign.
const add = [_]Stroke{
    .{ .{ 0.5, 0.26 }, .{ 0.5, 0.74 } },
    .{ .{ 0.26, 0.5 }, .{ 0.74, 0.5 } },
};

/// A slanted pencil, its tip at the bottom left.
const pencil = [_]Stroke{
    .{ .{ 0.30, 0.62 }, .{ 0.62, 0.30 } },
    .{ .{ 0.38, 0.70 }, .{ 0.70, 0.38 } },
    .{ .{ 0.62, 0.30 }, .{ 0.70, 0.38 } },
    .{ .{ 0.30, 0.62 }, .{ 0.27, 0.73 } },
    .{ .{ 0.27, 0.73 }, .{ 0.38, 0.70 } },
};

/// The body of the padlock; the shackle closes on it or stands open at the left.
const body = [_]Stroke{
    .{ .{ 0.30, 0.48 }, .{ 0.70, 0.48 } },
    .{ .{ 0.70, 0.48 }, .{ 0.70, 0.76 } },
    .{ .{ 0.70, 0.76 }, .{ 0.30, 0.76 } },
    .{ .{ 0.30, 0.76 }, .{ 0.30, 0.48 } },
    .{ .{ 0.50, 0.58 }, .{ 0.50, 0.66 } },
};

/// The arch of the padlock and its right leg; the left one is what tells `lock` from `unlock`.
const shackle = [_]Stroke{
    .{ .{ 0.38, 0.36 }, .{ 0.44, 0.28 } },
    .{ .{ 0.44, 0.28 }, .{ 0.56, 0.28 } },
    .{ .{ 0.56, 0.28 }, .{ 0.62, 0.36 } },
    .{ .{ 0.62, 0.36 }, .{ 0.62, 0.48 } },
};

/// The left leg reaches the body: closed.
const lock = body ++ shackle ++ [_]Stroke{.{ .{ 0.38, 0.36 }, .{ 0.38, 0.48 } }};
/// The left leg stops short of the body: open.
const unlock = body ++ shackle ++ [_]Stroke{.{ .{ 0.38, 0.36 }, .{ 0.38, 0.40 } }};

/// A trash can: the lid with its handle, the can and two ribs.
const trash = [_]Stroke{
    .{ .{ 0.26, 0.32 }, .{ 0.74, 0.32 } },
    .{ .{ 0.42, 0.32 }, .{ 0.42, 0.25 } },
    .{ .{ 0.42, 0.25 }, .{ 0.58, 0.25 } },
    .{ .{ 0.58, 0.25 }, .{ 0.58, 0.32 } },
    .{ .{ 0.32, 0.32 }, .{ 0.36, 0.76 } },
    .{ .{ 0.36, 0.76 }, .{ 0.64, 0.76 } },
    .{ .{ 0.64, 0.76 }, .{ 0.68, 0.32 } },
    .{ .{ 0.46, 0.42 }, .{ 0.46, 0.66 } },
    .{ .{ 0.54, 0.42 }, .{ 0.54, 0.66 } },
};

/// Two links, slanted, one into the other.
const chain = [_]Stroke{
    .{ .{ 0.28, 0.56 }, .{ 0.40, 0.44 } },
    .{ .{ 0.40, 0.44 }, .{ 0.50, 0.54 } },
    .{ .{ 0.50, 0.54 }, .{ 0.38, 0.66 } },
    .{ .{ 0.38, 0.66 }, .{ 0.28, 0.56 } },
    .{ .{ 0.50, 0.46 }, .{ 0.62, 0.34 } },
    .{ .{ 0.62, 0.34 }, .{ 0.72, 0.44 } },
    .{ .{ 0.72, 0.44 }, .{ 0.60, 0.56 } },
    .{ .{ 0.60, 0.56 }, .{ 0.50, 0.46 } },
    .{ .{ 0.42, 0.58 }, .{ 0.58, 0.42 } },
};

/// An arrow back to the left that bends down: undo.
const back = [_]Stroke{
    .{ .{ 0.28, 0.40 }, .{ 0.40, 0.28 } },
    .{ .{ 0.28, 0.40 }, .{ 0.40, 0.52 } },
    .{ .{ 0.28, 0.40 }, .{ 0.60, 0.40 } },
    .{ .{ 0.60, 0.40 }, .{ 0.72, 0.50 } },
    .{ .{ 0.72, 0.50 }, .{ 0.72, 0.60 } },
    .{ .{ 0.72, 0.60 }, .{ 0.60, 0.72 } },
    .{ .{ 0.60, 0.72 }, .{ 0.46, 0.72 } },
};

/// An "x"; the notices (`toast.zig`) draw theirs with it too.
const cross = [_]Stroke{
    .{ .{ 0.32, 0.32 }, .{ 0.68, 0.68 } },
    .{ .{ 0.68, 0.32 }, .{ 0.32, 0.68 } },
};
