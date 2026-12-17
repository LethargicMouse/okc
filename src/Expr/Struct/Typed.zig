const std = @import("std");
const StringHashMap = std.StringHashMapUnmanaged;
const log = std.log;
const mem = std.mem;

const Check = @import("../../Check.zig");
const Expr = @import("../../Expr.zig");
const Item = @import("../../Item.zig");
const Location = @import("../../Location.zig");
const main = @import("../../main.zig");
const Module = @import("../../Module.zig");
const Typ = @import("../../typ.zig").Typ;

bare: *Expr.Struct,
typ: Typ.Name,

const Typed = @This();

pub fn check(
    self: Typed,
    location: Location,
    ctx: Check,
) main.Error!Expr.Info {
    log.debug("check struct expr of `{f}`", .{self.typ});
    const err = Expr.Info{
        .typ = .err,
        .mutable = false,
    };
    const item = try Item.Info.getNamed(self.typ.name, ctx) orelse {
        ctx.s.failer.notDeclared(location, self.typ.name, Module.getName(ctx));
        return err;
    };
    item.used = true;
    const decl = try item.getTypDecl(self.typ, ctx) orelse {
        ctx.s.failer.notCompound(location, self.typ);
        return err;
    };
    const generics = try ctx.arena.allocator().alloc(Typ, decl.generics.len);
    if (self.typ.generics.len == 0) {
        @memset(generics, .any);
    } else {
        @memcpy(generics, self.typ.generics);
    }
    var resolve_map = StringHashMap(Typ).empty;
    defer resolve_map.deinit(ctx.gpa);
    for (decl.generics, generics) |generic, *typ| {
        try resolve_map.put(ctx.gpa, generic.b, .{ .lazy = .from(typ) });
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
            if (mem.eql(u8, entry.key_ptr.*, field.name)) {
                not_init = false;
                break;
            }
        }
        if (not_init) {
            ctx.s.failer.notInit(location, entry.key_ptr.*, self.typ.name);
        }
    }
    self.bare.typ = Typ{ .name = .{
        .generics = try ctx.typ_memo.save(generics, ctx.gpa, ctx.arena),
        .name = self.typ.name,
    } };
    return .{
        .typ = self.bare.typ,
        .mutable = false,
    };
}
