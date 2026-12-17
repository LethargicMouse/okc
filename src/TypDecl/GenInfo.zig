const std = @import("std");
const StringHashMap = std.StringHashMapUnmanaged;
const Allocator = std.mem.Allocator;

const Item = @import("../Item.zig");
const Layout = @import("../Layout.zig");
const TypDecl = @import("../TypDecl.zig");

fields: StringHashMap(TypDecl.Field.GenInfo),
variants: StringHashMap(usize),
default_fields: []const TypDecl.Field.DefaultedGenInfo,
layout: Layout,

pub fn deinit(self: *@This(), gpa: Allocator) void {
    self.fields.deinit(gpa);
    self.variants.deinit(gpa);
    gpa.free(self.default_fields);
    self.* = undefined;
}
