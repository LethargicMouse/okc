const std = @import("std");

const Codegen = @import("../Codegen.zig");
const Item = @import("../Item.zig");
const ok = @import("../ok.zig");

name: []const u8,
items: std.StringHashMap(Item.Kind),

pub fn get(name: []const u8, ctx: *Codegen) Codegen.Error!*@This() {
    if (ctx.modules.get(name)) |mod| {
        return mod;
    }
    std.log.debug("new gen mod `{s}`", .{name});
    const new = try ok.mods.items[ok.mods_map.get(name).?].makeGenInfo(ok.gpa, name);
    try ctx.modules.put(ok.gpa, name, new);
    return new;
}

pub fn init(gpa: std.mem.Allocator, name: []const u8) @This() {
    return .{
        .name = name,
        .items = .init(gpa),
    };
}

pub fn deinit(self: *@This()) void {
    self.items.deinit();
    self.* = undefined;
}
