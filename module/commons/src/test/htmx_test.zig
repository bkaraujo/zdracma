const std = @import("std");

const html = @import("lang/html.zig");
const Builder = html.Builder;
const htmx = @import("lang/htmx.zig");

test "swap styles, strategies and edges have their htmx text" {
    const styles = [_]htmx.HxSwap{ .inner_html, .outer_html, .text_content, .before_begin, .after_begin, .before_end, .after_end, .delete, .none };
    const texts = [_][]const u8{ "innerHTML", "outerHTML", "textContent", "beforebegin", "afterbegin", "beforeend", "afterend", "delete", "none" };
    for (styles, texts) |style, text| try std.testing.expectEqualStrings(text, style.token());
    const syncs = [_]htmx.HxSync{ .drop, .abort, .replace, .queue_first, .queue_last, .queue_all };
    const sync_texts = [_][]const u8{ "drop", "abort", "replace", "queue first", "queue last", "queue all" };
    for (syncs, sync_texts) |sync, text| try std.testing.expectEqualStrings(text, sync.token());
    try std.testing.expectEqualStrings("top", htmx.ScrollEdge.top.token());
    try std.testing.expectEqualStrings("bottom", htmx.ScrollEdge.bottom.token());
}

test "a swap spec joins its style and modifiers" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqualStrings("outerHTML", try (htmx.SwapSpec{ .style = .outer_html }).token(a));
    const full: htmx.SwapSpec = .{
        .style = .inner_html, .swap_ms = 50, .settle_ms = 100, .show = .top, .scroll = .bottom,
        .transition = true, .ignore_title = true, .focus_scroll = true,
    };
    try std.testing.expectEqualStrings(
        "innerHTML swap:50ms settle:100ms show:top scroll:bottom transition:true ignoreTitle:true focus-scroll:true",
        try full.token(a),
    );
    try std.testing.expectEqualStrings("none focus-scroll:false", try (htmx.SwapSpec{ .style = .none, .focus_scroll = false }).token(a));
}

test "attributes render with the html DSL" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var b = Builder.init(arena.allocator());
    const node = b.button(.{
        htmx.hxPost("/likes"), htmx.hxTarget("#likes"), htmx.hxSwap(.outer_html), htmx.hxConfirm("sure?"), htmx.hxTrigger("click"),
        htmx.hxGet("/g"), htmx.hxPut("/u"), htmx.hxPatch("/p"), htmx.hxDelete("/d"), htmx.hxSelect("#s"), htmx.hxIndicator("#i"),
        htmx.hxPushUrl("true"), htmx.hxInclude("#f"), htmx.hxBoost("true"), htmx.hxPrompt("name?"), htmx.hxPreserve, htmx.hxDisable,
        htmx.hxHistoryElt, htmx.hxValidate, htmx.hxHistoryOff, htmx.hxParams("not a,b"),
    });
    try std.testing.expectEqualStrings(
        "<button hx-post=\"/likes\" hx-target=\"#likes\" hx-swap=\"outerHTML\" hx-confirm=\"sure?\" hx-trigger=\"click\" hx-get=\"/g\" " ++
            "hx-put=\"/u\" hx-patch=\"/p\" hx-delete=\"/d\" hx-select=\"#s\" hx-indicator=\"#i\" hx-push-url=\"true\" hx-include=\"#f\" " ++
            "hx-boost=\"true\" hx-prompt=\"name?\" hx-preserve hx-disable hx-history-elt hx-validate=\"true\" hx-history=\"false\" " ++
            "hx-params=\"not a,b\"></button>",
        try b.render(node),
    );
}

test "composite attributes" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var b = Builder.init(arena.allocator());
    const node = b.div(.{
        htmx.hxSwapSpec(&b, .{ .style = .outer_html, .settle_ms = 100, .show = .top }),
        htmx.hxSwapOob(&b, .before_end, "#list"),
        htmx.hxSync(&b, "closest form", .replace),
        htmx.hxOn(&b, "click", "go()", false),
        htmx.hxOn(&b, "after-request", "done()", true),
        htmx.hxVals(&b, .{ .a = 1, .b = "x" }),
        htmx.hxHeaders(&b, .{ .token = "t" }),
    });
    try std.testing.expectEqualStrings(
        "<div hx-swap=\"outerHTML settle:100ms show:top\" hx-swap-oob=\"beforeend:#list\" hx-sync=\"closest form:replace\" hx-on:click=\"go()\" " ++
            "hx-on::after-request=\"done()\" hx-vals=\"{&quot;a&quot;:1,&quot;b&quot;:&quot;x&quot;}\" hx-headers=\"{&quot;token&quot;:&quot;t&quot;}\"></div>",
        try b.render(node),
    );
}

test "an event name that could inject markup is refused" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var b = Builder.init(arena.allocator());
    _ = htmx.hxOn(&b, "x y=\"", "go()", false);
    try std.testing.expectError(error.InvalidName, b.render(b.text("x")));
}

test "running out of memory is reported" {
    var b = Builder.init(std.testing.failing_allocator);
    _ = htmx.hxSwapSpec(&b, .{ .style = .none });
    try std.testing.expectError(error.OutOfMemory, b.render(b.text("x")));
    var c = Builder.init(std.testing.failing_allocator);
    _ = htmx.hxVals(&c, .{ .a = 1 });
    try std.testing.expectError(error.OutOfMemory, c.render(c.text("x")));
    var d = Builder.init(std.testing.failing_allocator);
    _ = htmx.hxHeaders(&d, .{ .a = 1 });
    try std.testing.expectError(error.OutOfMemory, d.render(d.text("x")));
    var r = htmx.Response.init(std.testing.failing_allocator);
    try std.testing.expectError(error.OutOfMemory, r.refresh());
}

const headers = [_]htmx.Header{
    .{ .name = "hx-request", .value = "true" },
    .{ .name = "HX-Target", .value = "#box" },
    .{ .name = "HX-Trigger", .value = "go" },
    .{ .name = "HX-Trigger-Name", .value = "btn" },
    .{ .name = "HX-Current-URL", .value = "http://x/y" },
    .{ .name = "HX-Prompt", .value = "ana" },
};

test "reads the request headers" {
    const request: htmx.Request = .{ .headers = &headers };
    try std.testing.expect(request.isHtmx());
    try std.testing.expect(!request.boosted());
    try std.testing.expect(!request.historyRestore());
    try std.testing.expect(request.fragment());
    try std.testing.expect(!request.navigation());
    try std.testing.expectEqualStrings("#box", request.target().?);
    try std.testing.expectEqualStrings("go", request.trigger().?);
    try std.testing.expectEqualStrings("btn", request.triggerName().?);
    try std.testing.expectEqualStrings("http://x/y", request.currentUrl().?);
    try std.testing.expectEqualStrings("ana", request.prompt().?);
    try std.testing.expectEqual(null, request.header("X-Other"));
}

test "boosted and history requests are navigation, not fragments" {
    const boosted: htmx.Request = .{ .headers = &.{ .{ .name = "HX-Request", .value = "true" }, .{ .name = "HX-Boosted", .value = "true" } } };
    try std.testing.expect(boosted.navigation());
    try std.testing.expect(!boosted.fragment());
    const restore: htmx.Request = .{ .headers = &.{
        .{ .name = "HX-Request", .value = "true" },
        .{ .name = "HX-Boosted", .value = "true" },
        .{ .name = "HX-History-Restore-Request", .value = "true" },
    } };
    try std.testing.expect(!restore.navigation());
    try std.testing.expect(!restore.fragment());
    const plain: htmx.Request = .{ .headers = &.{.{ .name = "HX-Request", .value = "yes" }} };
    try std.testing.expect(!plain.isHtmx());
    try std.testing.expect(std.mem.indexOf(u8, htmx.vary, "HX-Request") != null);
}

fn headerValue(list: []const htmx.Header, name: []const u8) ?[]const u8 {
    for (list) |item| if (std.mem.eql(u8, item.name, name)) return item.value;
    return null;
}

test "writes the response headers" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var r = htmx.Response.init(arena.allocator());
    try r.redirect("/login");
    try r.location("/orders");
    try r.refresh();
    try r.retarget("#errors");
    try r.reselect("#r");
    try r.reswap(.{ .style = .inner_html });
    try r.pushUrl("/a");
    try r.replaceUrl("/b");
    try r.noPushUrl();
    try r.noReplaceUrl();
    try r.pushUrl("/c");
    const out = try r.finish();
    try std.testing.expectEqualStrings("/login", headerValue(out, "HX-Redirect").?);
    try std.testing.expectEqualStrings("/orders", headerValue(out, "HX-Location").?);
    try std.testing.expectEqualStrings("true", headerValue(out, "HX-Refresh").?);
    try std.testing.expectEqualStrings("#errors", headerValue(out, "HX-Retarget").?);
    try std.testing.expectEqualStrings("#r", headerValue(out, "HX-Reselect").?);
    try std.testing.expectEqualStrings("innerHTML", headerValue(out, "HX-Reswap").?);
    try std.testing.expectEqualStrings("/c", headerValue(out, "HX-Push-Url").?);
    try std.testing.expectEqualStrings("false", headerValue(out, "HX-Replace-Url").?);
    try std.testing.expectEqual(null, headerValue(out, "HX-Trigger"));
}

test "events gather per header" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var names = htmx.Response.init(arena.allocator());
    try names.trigger("a");
    try names.trigger("b");
    try names.triggerAfterSwap("s");
    try names.triggerAfterSettle("t");
    const plain = try names.finish();
    try std.testing.expectEqualStrings("a, b", headerValue(plain, "HX-Trigger").?);
    try std.testing.expectEqualStrings("s", headerValue(plain, "HX-Trigger-After-Swap").?);
    try std.testing.expectEqualStrings("t", headerValue(plain, "HX-Trigger-After-Settle").?);
    var detailed = htmx.Response.init(arena.allocator());
    try detailed.trigger("plain");
    try detailed.triggerWith("toast", .{ .msg = "Saved" });
    try std.testing.expectEqualStrings("{\"plain\":\"\",\"toast\":{\"msg\":\"Saved\"}}", headerValue(try detailed.finish(), "HX-Trigger").?);
}

test "a value with a line break would split the header" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var r = htmx.Response.init(arena.allocator());
    try std.testing.expectError(error.InvalidValue, r.redirect("/x\r\nSet-Cookie: a=b"));
    try std.testing.expectError(error.InvalidValue, r.pushUrl("/x\ny"));
}

test "response errors from memory" {
    var r = htmx.Response.init(std.testing.failing_allocator);
    try std.testing.expectError(error.OutOfMemory, r.trigger("a"));
    try std.testing.expectError(error.OutOfMemory, r.triggerWith("a", .{ .b = 1 }));
    try std.testing.expectError(error.OutOfMemory, r.reswap(.{ .style = .none }));
    var s = htmx.Response.init(std.testing.allocator);
    defer s.triggers.deinit(std.testing.allocator);
    try s.trigger("a");
    s.a = std.testing.failing_allocator;
    try std.testing.expectError(error.OutOfMemory, s.finish());
}
