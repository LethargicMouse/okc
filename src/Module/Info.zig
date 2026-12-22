const std = @import("std");
const Allocator = std.mem.Allocator;
const StringHashMap = std.StringHashMapUnmanaged;
const bit_set = std.bit_set;
const debug = std.debug;
const log = std.log;

const Check = @import("../Check.zig");
const Item = @import("../Item.zig");
const Location = @import("../Location.zig");
const ok = @import("../ok.zig");
const Error = ok.Error;
const Module = @import("../Module.zig");
const Scope = @import("../Scope.zig");

map: StringHashMap(usize) = .empty,
registered: bit_set.Dynamic,
items: []Item.Info,

const Info = @This();

pub fn getItem(name: []const u8, ctx: Check) Error!?*Item.Info {
    log.debug(
        "Module.getItem `{s}` scope {x} mod {s}",
        .{ name, Scope.debugId(ctx.scope), Module.getName(ctx) },
    );
    var mod_info = ok.mods_info.items[ctx.mod_id];
    const mod = ok.mods.items[ctx.mod_id];
    const item_id = mod_info.map.get(name) orelse return null;
    debug.assert(item_id < mod_info.items.len);
    log.debug("found #{}", .{item_id});
    if (!mod_info.registered.isSet(item_id)) {
        const info = try mod.items[item_id].makeInfo(ctx.inScope(null));
        mod_info.items[item_id] = info;
        mod_info.registered.set(item_id);
    }
    return &mod_info.items[item_id];
}

pub fn getCurrent(ctx: Check) *Info {
    return &ok.mods_info.items[ctx.mod_id];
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
        ctx.s.failer.fail(item.name.loc, "item `main` is not a function", .{});
    }
    item.used = true;
}

pub fn checkUsage(id: u32, ctx: Check) void {
    const info = ok.mods_info.items[id];
    const mod = ok.mods.items[id];
    for (info.items, 0..) |item, i| {
        if (info.registered.isSet(i)) {
            item.checkUsage(ctx);
        } else {
            ctx.s.failer.unused(mod.items[i].name);
        }
    }
}

pub fn init(len: usize, gpa: Allocator) Allocator.Error!Info {
    return .{
        .registered = try .initEmpty(gpa, len),
        .items = try gpa.alloc(Item.Info, len),
    };
}

pub fn deinit(self: *Info) void {
    for (self.items, 0..) |*item, i| {
        if (self.registered.isSet(i)) {
            item.kind.deinit(ok.gpa);
        }
    }
    ok.gpa.free(self.items);
    self.registered.deinit(ok.gpa);
    self.map.deinit(ok.gpa);
    self.* = undefined;
}
