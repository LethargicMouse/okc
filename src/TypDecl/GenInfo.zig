const std = @import("std");

const Item = @import("../Item.zig");
const Layout = @import("../Layout.zig");
const TypDecl = @import("../TypDecl.zig");

fields: std.StringHashMap(TypDecl.Field.GenInfo),
variants: std.StringHashMap(usize),
default_fields: []const TypDecl.Field.DefaultedGenInfo,
layout: Layout,

pub fn deinit(self: *@This(), gpa: std.mem.Allocator) void {
    self.fields.deinit();
    self.variants.deinit();
    gpa.free(self.default_fields);
    self.* = undefined;
}
