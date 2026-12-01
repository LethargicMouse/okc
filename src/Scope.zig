const std = @import("std");
const log = std.log;
const Allocator = std.mem.Allocator;
const ArrayList = std.ArrayList;
const StringHashMap = std.StringHashMap;
const debug = std.debug;

const Check = @import("Check.zig");
const fail = @import("fail.zig");
const Item = @import("Item.zig");
const Location = @import("Location.zig");
const Module = @import("Module.zig");
const Stmt = @import("Stmt.zig");

parent: ?*Scope,
map: StringHashMap(Item.Info),

const Scope = @This();

pub fn debugId(self: ?*const Scope) u16 {
    return if (self) |scope| @intCast(@intFromPtr(scope) & 0xffff) else 0;
}

pub fn init(gpa: Allocator, parent: ?*Scope) Scope {
    log.debug("new scope with parent {x}", .{debugId(parent)});
    return .{ .map = .init(gpa), .parent = parent };
}

pub fn newLayer(self: *Scope, gpa: Allocator) !void {
    try self.layers.append(gpa, .init(gpa));
}

pub fn deinit(self: *Scope, ctx: Check) void {
    var iter = self.map.valueIterator();
    while (iter.next()) |item| {
        item.checkUsage(ctx);
    }
    self.map.deinit();
    self.* = undefined;
}

pub fn reg(
    self: Scope,
    item: Item.Info,
) !void {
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
