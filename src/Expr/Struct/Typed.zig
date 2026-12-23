const std = @import("std");
const StringHashMap = std.StringHashMapUnmanaged;
const log = std.log;
const mem = std.mem;

const Check = @import("../../Check.zig");
const Expr = @import("../../Expr.zig");
const Item = @import("../../Item.zig");
const Location = @import("../../Location.zig");
const ok = @import("../../ok.zig");
const Error = ok.Error;
const Module = @import("../../Module.zig");
const Typ = @import("../../typ.zig").Typ;

bare: *Expr.Struct,
typ: Typ,

const Typed = @This();

pub fn check(
    self: Typed,
    location: Location,
    ctx: Check,
) Error!Expr.Info {
    log.debug("check struct expr of `{f}`", .{self.typ});
    const err = Expr.Info{
        .typ = .err,
        .mutable = false,
    };
    const nametyp = if (self.typ == .name) self.typ.name else {
        ctx.s.failer.notCompound(location, self.typ);
        return err;
    };
    const mitem = try Item.Info.getNamed(nametyp.name, ctx);
    const item = mitem.?;
    item.used = true;
    const decl = try item.getTypDecl(ctx) orelse {
        ctx.s.failer.notCompound(location, self.typ);
        return err;
    };
    const generics = try ok.arena.allocator().alloc(Typ, decl.generics.len);
    if (nametyp.generics.len == 0)
        @memset(generics, .any)
    else
        @memcpy(generics, nametyp.generics);

    var resolve_map = StringHashMap(Typ).empty;
    defer resolve_map.deinit(ok.gpa);
    for (decl.generics, generics) |generic, *typ| {
        try resolve_map.put(ok.gpa, generic.b, .{ .lazy = .from(typ) });
    }
    for (self.bare.fields) |*field| {
        try field.check(self.typ, decl.fields, resolve_map, ctx);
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
            ctx.s.failer.notInit(location, entry.key_ptr.*, nametyp.name);
        }
    }
    self.bare.typ = Typ{ .name = .{
        .generics = try ctx.typ_memo.save(generics),
        .name = self.typ.name.name,
    } };
    return .{
        .typ = self.bare.typ,
        .mutable = false,
    };
}
