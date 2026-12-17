//! Entry point of the android client. Empty until its window exists.
const std = @import("std");

const apps = @import("infrastructure/ui/platform/app.zig");

pub fn main(_: std.process.Init, _: apps.App) void {}
