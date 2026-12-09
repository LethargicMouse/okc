const std = @import("std");
const Allocator = std.mem.Allocator;
const StringHashMap = std.StringHashMap;
const bit_set = std.bit_set;
const debug = std.debug;
const log = std.log;

const Check = @import("../Check.zig");
const Item = @import("../Item.zig");
const Location = @import("../Location.zig");
const main = @import("../main.zig");
const Module = @import("../Module.zig");
const Scope = @import("../Scope.zig");

map: StringHashMap(usize),
registered: bit_set.Dynamic,
ast_items: []Item,
items: []Item.Info,

const Info = @This();

pub fn getItem(name: []const u8, ctx: Check) main.Error!?*Item.Info {
    log.debug(
        "Module.getItem `{s}` scope {x} mod {s}",
        .{ name, Scope.debugId(ctx.scope), Module.getName(ctx) },
    );
    var self = getCurrent(ctx);
    const item_id = self.map.get(name) orelse return null;
    debug.assert(item_id < self.items.len);
    log.debug("found #{}", .{item_id});
    if (!self.registered.isSet(item_id)) {
        const info = try self.ast_items[item_id].makeInfo(ctx.inScope(null));
        self = getCurrent(ctx); // in case it was a mod load
        self.items[item_id] = info;
        self.registered.set(item_id);
    }
    return &self.items[item_id];
}

pub fn getCurrent(ctx: Check) *Info {
    return &ctx.program.modules.items[ctx.mod_id];
}

pub fn getNamed(name: []const u8, ctx: anytype) ?Info {
    const index = ctx.program.map.get(name) orelse return null;
    return ctx.program.modules.items[index];
}

pub fn checkMain(self: Info, location: Location, ctx: Check) void {
    const main_id = self.map.get("main") orelse {
        ctx.s.failer.fail(location, "`main` function not found", .{});
        return;
    };
    const item = &self.items[main_id];
    if (item.kind != .fun) {
        ctx.s.failer.fail(item.location, "item `main` is not a function", .{});
    }
    item.used = true;
}

pub fn checkUsage(self: Info, ctx: Check) void {
    for (self.items, 0..) |item, i| {
        if (self.registered.isSet(i)) {
            item.checkUsage(ctx);
        } else {
            ctx.s.failer.unused(self.ast_items[i].location, self.ast_items[i].name);
        }
    }
}

pub fn init(ast_items: []Item, gpa: Allocator) Allocator.Error!Info {
    return .{
        .ast_items = ast_items,
        .map = .init(gpa),
        .registered = try .initEmpty(gpa, ast_items.len),
        .items = try gpa.alloc(Item.Info, ast_items.len),
    };
}

pub fn deinit(self: *Info, gpa: Allocator) void {
    for (self.items, 0..) |*item, i| {
        if (self.registered.isSet(i)) {
            item.kind.deinit(gpa);
        }
    }
    gpa.free(self.items);
    self.registered.deinit(gpa);
    self.map.deinit();
    self.* = undefined;
}
