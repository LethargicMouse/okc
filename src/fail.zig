const std = @import("std");
const log = std.log;

pub fn bug(comptime fmt: []const u8, args: anytype) noreturn {
    log.err(fmt, .{});
    log.info("this is a bug, report it pls", args);
    unreachable;
}
