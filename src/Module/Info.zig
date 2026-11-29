const std = @import("std");

const Check = @import("../Check.zig");
const Failer = @import("../Failer.zig");
const Item = @import("../Item.zig");
const Location = @import("../Location.zig");
const Module = @import("../Module.zig");

map: std.StringHashMap(usize),
registered: std.bit_set.Dynamic,
ast_items: []Item,
items: std.ArrayList(Item.Info) = .empty,

const Info = @This();

pub fn getItem(self: *Info, name: []const u8, ctx: *Check) !?*Item.Info {
    const id = self.map.get(name) orelse return null;
    std.debug.assert(id < self.items.items.len);
    if (id < self.ast_items.len and !self.registered.isSet(id)) {
        const info = try self.ast_items[id].makeInfo(ctx);
        self.items.items[id] = info;
        self.registered.set(id);
    }
    return &self.items.items[id];
}

pub fn getCurrent(ctx: *Check) *Info {
    return &ctx.program.modules.items[ctx.mod_id];
}

pub fn getNamed(name: []const u8, ctx: anytype) ?Info {
    const index = ctx.program.map.get(name) orelse return null;
    return ctx.program.modules.items[index];
}

pub fn checkMain(self: Info, location: Location, ctx: *Check) void {
    const id = self.map.get("main") orelse {
        ctx.failer.fail(location, "`main` function not found", .{});
        return;
    };
    const item = &self.items.items[id];
    if (item.kind != .fun) {
        ctx.failer.fail(item.location, "item `main` is not a function", .{});
    }
    item.used = true;
}

pub fn checkUsage(self: Info, failer: *Failer) void {
    for (self.items.items) |item| {
        item.checkUsage(failer);
    }
}

pub fn init(ast_items: []Item, gpa: std.mem.Allocator) !Info {
    var items = try std.ArrayList(Item.Info).initCapacity(gpa, ast_items.len);
    items.expandToCapacity();
    return .{
        .ast_items = ast_items,
        .map = .init(gpa),
        .registered = try .initEmpty(gpa, ast_items.len),
        .items = items,
    };
}

pub fn deinit(self: *Info, gpa: std.mem.Allocator) void {
    for (self.items.items) |*item| {
        item.kind.deinit(gpa);
    }
    self.items.deinit(gpa);
    self.registered.deinit(gpa);
    self.map.deinit();
    self.* = undefined;
}
