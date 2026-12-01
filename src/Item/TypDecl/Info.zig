const std = @import("std");

const Check = @import("../../Check.zig");
const Codegen = @import("../../Codegen.zig");
const Expr = @import("../../Expr.zig");
const Failer = @import("../../Failer.zig");
const Item = @import("../../Item.zig");
const Location = @import("../../Location.zig");
const Module = @import("../../Module.zig");
const Parser = @import("../../Parser.zig");
const Stmt = @import("../../Stmt.zig");
const Typ = @import("../../typ.zig").Typ;
const Val = @import("../../val.zig").Val;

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
