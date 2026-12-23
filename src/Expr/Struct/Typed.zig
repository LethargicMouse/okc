const std = @import("std");
const StringHashMap = std.StringHashMapUnmanaged;
const log = std.log;
const mem = std.mem;

const Check = @import("../../Check.zig");
const Expr = @import("../../Expr.zig");
const Location = @import("../../Location.zig");
const ok = @import("../../ok.zig");
const Error = ok.Error;
const Typ = @import("../../typ.zig").Typ;

bare: *Expr.Struct,
typ: Typ,

const Typed = @This();

pub fn check(self: Typed, loc: Location, ctx: Check) Error!Expr.Info {
    log.debug("check struct expr of `{f}`", .{self.typ});
    const err = Expr.Info{
        .typ = .err,
        .mutable = false,
    };
    const idtyp = if (self.typ == .id) self.typ.id else {
        ctx.s.failer.notCompound(loc, self.typ);
        return err;
    };
    idtyp.item.used = true;
    const decl = if (idtyp.item.kind == .typ_decl) idtyp.item.kind.typ_decl else {
        ctx.s.failer.notCompound(loc, self.typ);
        return err;
    };
    const generics = try ok.arena.allocator().alloc(Typ, decl.generics.len);
    if (idtyp.generics.len == 0) {
        @memset(generics, .any);
    } else @memcpy(generics, idtyp.generics);

    var resolve_map = StringHashMap(Typ).empty;
    defer resolve_map.deinit(ok.gpa);
    for (decl.generics, generics) |generic, *typ| {
        try resolve_map.put(ok.gpa, generic.b, .{ .lazy = .from(typ) });
    }
    for (self.bare.fields) |*field| {
        try field.check(self.typ, decl, resolve_map, ctx);
    }
    for (decl.fields) |fdecl| {
        if (fdecl.default != null) continue;
        var not_init = true;
        for (self.bare.fields) |field| {
            if (mem.eql(u8, fdecl.name.b, field.name)) {
                not_init = false;
                break;
            }
        }
        if (not_init) ctx.s.failer.notInit(loc, fdecl.name.b, idtyp.item.name.b);
    }
    self.bare.typ = .{ .id = .{
        .mod_id = idtyp.mod_id,
        .item = idtyp.item,
        .generics = try ctx.typ_memo.save(generics),
    } };
    return .{
        .typ = self.bare.typ,
        .mutable = false,
    };
}
