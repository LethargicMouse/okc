const std = @import("std");

const Check = @import("../../Check.zig");
const Item = @import("../../Item.zig");

generics: []const Item.Generic,
fields: std.StringHashMap(Item.TypDecl.Field.Info),
variants: std.StringHashMap(Item.TypDecl.Variant.Info),

pub fn checkUsage(self: @This(), ctx: Check) void {
    var iter = self.fields.iterator();
    while (iter.next()) |entry| {
        if (!entry.value_ptr.used) {
            ctx.s.failer.unused(entry.value_ptr.location, entry.key_ptr.*);
        }
    }
}

pub fn deinit(self: *@This()) void {
    self.fields.deinit();
    self.variants.deinit();
    self.* = undefined;
}
