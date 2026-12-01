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

bare: *Expr.Struct,
typ: Typ.Name,

pub fn check(
    self: @This(),
    location: Location,
    ctx: Check.Fun,
) !Expr.Info {
    std.log.debug("check struct expr of `{f}`", .{self.typ});
    const err = Expr.Info{
        .typ = .err,
        .mutable = false,
    };
    const item = try Item.Info.getNamed(self.typ.name, ctx.global()) orelse {
        ctx.s.failer.notDeclared(location, self.typ.name, Module.getName(ctx.global()));
        return err;
    };
    item.used = true;
    const decl = try item.getTypDecl(self.typ, ctx.global()) orelse {
        ctx.s.failer.notCompound(location, self.typ);
        return err;
    };
    const generics = try ctx.arena.allocator().alloc(Typ, decl.generics.len);
    if (self.typ.generics.len == 0) {
        @memset(generics, .any);
    } else {
        @memcpy(generics, self.typ.generics);
    }
    var resolve_map: std.StringHashMap(Typ) = .init(ctx.gpa);
    defer resolve_map.deinit();
    for (decl.generics, generics) |generic, *typ| {
        try resolve_map.put(generic.name, .{ .lazy = .from(typ) });
    }
    for (self.bare.fields) |*field| {
        try field.check(.{ .name = self.typ }, decl.fields, resolve_map, ctx);
    }
    var iter = decl.fields.iterator();
    while (iter.next()) |entry| {
        if (entry.value_ptr.defaulted) {
            continue;
        }
        var not_init = true;
        for (self.bare.fields) |field| {
            if (std.mem.eql(u8, entry.key_ptr.*, field.name)) {
                not_init = false;
                break;
            }
        }
        if (not_init) {
            ctx.s.failer.notInit(location, entry.key_ptr.*, self.typ.name);
        }
    }
    self.bare.typ = Typ{ .name = .{
        .generics = try Typ.memo.save(generics, ctx.arena),
        .name = self.typ.name,
    } };
    return .{
        .typ = self.bare.typ,
        .mutable = false,
    };
}
