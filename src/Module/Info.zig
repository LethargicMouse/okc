const std = @import("std");
const StringHashMap = std.StringHashMap;
const bit_set = std.bit_set;
const debug = std.debug;
const log = std.log;

const Scope = @import("../Scope.zig");
const Check = @import("../Check.zig");
const Failer = @import("../Failer.zig");
const Item = @import("../Item.zig");
const Location = @import("../Location.zig");
const Module = @import("../Module.zig");

map: StringHashMap(usize),
registered: bit_set.Dynamic,
ast_items: []Item,
items: []Item.Info,

const Info = @This();

pub fn getItem(self: *Info, name: []const u8, ctx: Check) !?*Item.Info {
    debug.print("0. {} {*}\n", .{ self.items.len, self.items.ptr });
    log.debug(
        "Module.getItem `{s}` scope {x} mod {s}",
        .{ name, Scope.debugId(ctx.scope), Module.getName(ctx) },
    );
    debug.print("1. {} {*}\n", .{ self.items.len, self.items.ptr });
    const id = self.map.get(name) orelse return null;
    debug.print("2. {} {*}\n", .{ self.items.len, self.items.ptr });
    debug.assert(id < self.items.len);
    debug.print("3. {} {*}\n", .{ self.items.len, self.items.ptr });
    log.debug("found #{}", .{id});
    debug.print("4. {} {*}\n", .{ self.items.len, self.items.ptr });
    if (!self.registered.isSet(id)) {
        debug.print("5. {} {*}\n", .{ self.items.len, self.items.ptr });
        const info = try self.ast_items[id].makeInfo(ctx.inScope(null));
        debug.print("6. {} {*}\n", .{ self.items.len, self.items.ptr });
        self.items[id] = info;
        self.registered.set(id);
    }
    return &self.items[id];
}

pub fn getCurrent(ctx: Check) *Info {
    return &ctx.program.modules.items[ctx.mod_id];
}

pub fn getNamed(name: []const u8, ctx: anytype) ?Info {
    const index = ctx.program.map.get(name) orelse return null;
    return ctx.program.modules.items[index];
}

pub fn checkMain(self: Info, location: Location, ctx: Check) void {
    const id = self.map.get("main") orelse {
        ctx.s.failer.fail(location, "`main` function not found", .{});
        return;
    };
    const item = &self.items[id];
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

pub fn init(ast_items: []Item, gpa: std.mem.Allocator) !Info {
    return .{
        .ast_items = ast_items,
        .map = .init(gpa),
        .registered = try .initEmpty(gpa, ast_items.len),
        .items = try gpa.alloc(Item.Info, ast_items.len),
    };
}

pub fn deinit(self: *Info, gpa: std.mem.Allocator) void {
    for (self.items) |*item| {
        item.kind.deinit(gpa);
    }
    gpa.free(self.items);
    self.registered.deinit(gpa);
    self.map.deinit();
    self.* = undefined;
}
