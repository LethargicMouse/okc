const std = @import("std");
const log = std.log;
const StringHashMap = std.StringHashMapUnmanaged;

const Check = @import("Check.zig");
const Codegen = @import("Codegen.zig");
const Expr = @import("Expr.zig");
const Header = @import("Header.zig");
const Item = @import("Item.zig");
const ok = @import("ok.zig");
const Error = ok.Error;
const Typ = @import("typ.zig").Typ;
const Val = @import("val.zig").Val;

// Typ.Id unwrapped for generics to be mutable (lazies point there)
mod_id: u32,
item: *Item,
generics: []Typ,
typ: Typ.Fun,

const FunPtr = @This();

pub fn gen(self: FunPtr, ctx: *Codegen) Codegen.Error!Val.Typed {
    const generics = try ok.gpa.dupe(Typ, self.generics);
    defer ok.gpa.free(generics);
    for (generics) |*typ| {
        typ.* = try typ.solve();
        typ.* = try typ.resolve(ctx.resolve_map);
    }
    var id = Typ.Id{
        .mod_id = self.mod_id,
        .item = self.item,
        .generics = try ok.typ_memo.save(generics),
    };
    var val = Val{ .global = id };
    if (id.item.kind == .ext_fun) {
        id.generics = &.{};
        val = .{ .ext = id.item.name.b };
    }
    const typ: Typ = .{ .fun = self.typ };
    const solved = try typ.solve();
    const resolved = try solved.resolve(ctx.resolve_map);
    try ctx.fun_queue.append(ok.gpa, .{ .id = id, .fun = resolved.fun });
    return .{ .typ = solved, .b = val };
}

pub fn check(self: *FunPtr, header: Header, item: *Item, ctx: Check) Error!Expr.Info {
    var map = StringHashMap(Typ).empty;
    defer map.deinit(ok.gpa);
    self.mod_id = ctx.mod_id;
    self.item = item;
    self.generics = try ok.arena.allocator().alloc(Typ, header.generics.len);
    @memset(self.generics, .any);
    for (header.generics, self.generics[0..header.generics.len]) |generic, *typ| {
        try map.put(ok.gpa, generic.b, .{ .lazy = .from(typ) });
    }
    const params = try ok.gpa.alloc(Typ, header.params.len);
    defer ok.gpa.free(params);
    for (header.params, params) |param, *target| {
        target.* = try param.typ.resolve(map);
    }
    const ret_typ = try header.ret_typ.resolve(map);
    self.typ = .{
        .params = try ctx.typ_memo.save(params),
        .ret_typ = try ctx.typ_memo.box(ret_typ),
        .context = header.context,
    };
    log.debug("got fun ref {f}", .{self.typ});
    return .{
        .typ = .{ .fun = self.typ },
        .mutable = false,
    };
}
