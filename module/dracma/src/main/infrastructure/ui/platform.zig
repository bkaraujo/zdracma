//! The window of each system and what comes from it: `app`, what a platform asks of the application; `event`, what it tells
//! it; and the `main` of each one.
//!
//! The public API of `ui/platform`: the files of `infrastructure/ui/platform/` are private, and the build refuses them
//! to the rest of the code (`layer`).
pub const android = @import("infrastructure/ui/platform/android/main.zig");
pub const app = @import("infrastructure/ui/platform/app.zig");
pub const event = @import("infrastructure/ui/platform/event.zig");
pub const appearance = @import("infrastructure/ui/platform/linux/appearance.zig");
pub const linux = @import("infrastructure/ui/platform/linux/main.zig");
pub const windows = @import("infrastructure/ui/platform/windows/main.zig");
