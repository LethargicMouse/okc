const std = @import("std");
const log = std.log;
const Allocator = std.mem.Allocator;
const StringHashMap = std.StringHashMapUnmanaged;
const debug = std.debug;

const Check = @import("Check.zig");
const fail = @import("fail.zig");
const Item = @import("Item.zig");
const ok = @import("ok.zig");

parent: ?*Scope,
map: StringHashMap(Item.Info) = .empty,

const Scope = @This();

pub fn debugId(self: ?*const Scope) u16 {
    return if (self) |scope| @intCast(@intFromPtr(scope) & 0xffff) else 0;
}

pub fn init(parent: ?*Scope) Scope {
    log.debug("new scope with parent {x}", .{debugId(parent)});
    return .{ .parent = parent };
}

pub fn newLayer(self: *Scope, gpa: Allocator) Allocator.Error!void {
    try self.layers.append(gpa, .init(gpa));
}

pub fn deinit(self: *Scope, ctx: Check) void {
    var iter = self.map.valueIterator();
    while (iter.next()) |item| {
        item.checkUsage(ctx);
    }
    self.map.deinit(ok.gpa);
    self.* = undefined;
}

pub fn reg(
    self: Scope,
    item: Item.Info,
) Allocator.Error!void {
    if (self.layers.lastPtr()) |layer| {
        try layer.put(item.name, item);
    } else {
        fail.bug("Scope.reg with no layer", .{});
    }
}

pub fn getItem(self: *Scope, name: []const u8) ?*Item.Info {
    var current = self;
    while (true) {
        if (current.map.getPtr(name)) |item| {
            return item;
        }
        current = current.parent orelse return null;
    }
}
