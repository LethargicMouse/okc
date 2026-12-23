const std = @import("std");
const log = std.log;
const StringHashMap = std.StringHashMapUnmanaged;
const debug = std.debug;

const Check = @import("Check.zig");
const Item = @import("Item.zig");
const ok = @import("ok.zig");

parent: ?*Scope,
map: StringHashMap(Item) = .empty,

const Scope = @This();

pub fn debugId(self: ?*const Scope) u16 {
    return if (self) |scope| @intCast(@intFromPtr(scope) & 0xffff) else 0;
}

pub fn init(parent: ?*Scope) Scope {
    log.debug("new scope with parent {x}", .{debugId(parent)});
    return .{ .parent = parent };
}

pub fn deinit(self: *Scope, ctx: Check) void {
    var iter = self.map.valueIterator();
    while (iter.next()) |item| {
        item.checkUsage(ctx);
    }
    self.map.deinit(ok.gpa);
    self.* = undefined;
}

pub fn getItem(self: *Scope, name: []const u8) ?*Item {
    var current = self;
    while (true) {
        if (current.map.getPtr(name)) |item| return item;
        current = current.parent orelse return null;
    }
}
