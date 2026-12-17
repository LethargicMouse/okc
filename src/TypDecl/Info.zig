const std = @import("std");
const StringHashMap = std.StringHashMapUnmanaged;
const Allocator = std.mem.Allocator;

const Check = @import("../Check.zig");
const Item = @import("../Item.zig");
const Name = @import("../Name.zig");
const TypDecl = @import("../TypDecl.zig");

const Info = @This();
generics: []const Name,
fields: StringHashMap(TypDecl.Field.Info) = .empty,
variants: StringHashMap(TypDecl.Variant) = .empty,

pub fn checkUsage(self: Info, ctx: Check) void {
    var iter = self.fields.iterator();
    while (iter.next()) |entry| {
        if (!entry.value_ptr.used) {
            ctx.s.failer.unused(.{ .loc = entry.value_ptr.location, .b = entry.key_ptr.* });
        }
    }
}

pub fn deinit(self: *Info, gpa: Allocator) void {
    self.fields.deinit(gpa);
    self.variants.deinit(gpa);
    self.* = undefined;
}
