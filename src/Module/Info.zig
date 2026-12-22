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

registered: bit_set.Dynamic,
items: []Item.Info,

const Info = @This();

pub fn get(id: u32) *Info {
    return &ok.mods_info.items[id];
}

pub fn getItem(name: []const u8, ctx: Check) Error!?*Item.Info {
    log.debug(
        "Module.getItem `{s}` scope {x} mod {s}",
        .{ name, Scope.debugId(ctx.scope), Module.getName(ctx) },
    );
    const item_id = Module.get(ctx.mod_id).map.get(name) orelse return null;
    debug.assert(item_id < get(ctx.mod_id).items.len);
    log.debug("found #{}", .{item_id});
    if (!get(ctx.mod_id).registered.isSet(item_id)) {
        const info = try Module.get(ctx.mod_id).items[item_id].makeInfo(ctx.inScope(null));
        get(ctx.mod_id).items[item_id] = info;
        get(ctx.mod_id).registered.set(item_id);
    }
    return &get(ctx.mod_id).items[item_id];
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
    self.* = undefined;
}
