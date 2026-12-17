const std = @import("std");
const log = std.log;
const StringHashMap = std.StringHashMapUnmanaged;

const Check = @import("Check.zig");
const Codegen = @import("Codegen.zig");
const Expr = @import("Expr.zig");
const Item = @import("Item.zig");
const main = @import("main.zig");
const Typ = @import("typ.zig").Typ;
const Val = @import("val.zig").Val;

// mutable cuz lazies that are returned by `fillFromHeader` point here
generics: []Typ,
typ: Typ.Fun,

const FunPtr = @This();

pub fn gen(self: FunPtr, fun_name: []const u8, ctx: *Codegen) Codegen.Error!Val.Typed {
    const generics = try ctx.gpa.dupe(Typ, self.generics);
    defer ctx.gpa.free(generics);
    for (generics) |*typ| {
        typ.* = try typ.solve(ctx.typUpdate());
        typ.* = try typ.resolve(ctx.typResolve(ctx.resolve_map));
    }
    var name = Typ.Name{
        .name = fun_name,
        .generics = try ctx.typ_memo.save(generics, ctx.gpa, ctx.arena),
    };
    if (ctx.module.items.get(fun_name).? == .ext_fun) {
        name.generics = &.{};
    }
    const typ: Typ = .{ .fun = self.typ };
    const solved = try typ.solve(ctx.typUpdate());
    const resolved = try solved.resolve(ctx.typResolve(ctx.resolve_map));
    try ctx.fun_queue.append(ctx.gpa, .{
        .module = ctx.module,
        .name = name,
        .fun = resolved.fun,
    });
    return .{
        .typ = solved,
        .b = .{ .global = name },
    };
}

pub fn check(
    self: *FunPtr,
    header: *const Item.Fun.Header,
    ctx: Check,
) main.Error!Expr.Info {
    var resolve_map = StringHashMap(Typ).empty;
    defer resolve_map.deinit(ctx.gpa);
    self.generics = try ctx.arena.allocator().alloc(Typ, header.generics.len);
    @memset(self.generics, .any);
    for (header.generics, self.generics[0..header.generics.len]) |generic, *typ| {
        try resolve_map.put(ctx.gpa, generic.b, .{ .lazy = .from(typ) });
    }
    const params = try ctx.gpa.alloc(Typ, header.params.len);
    defer ctx.gpa.free(params);
    for (header.params, params) |param, *target| {
        target.* = try param.typ.resolve(ctx.typResolve(resolve_map));
    }
    const ret_typ = try header.ret_typ.resolve(ctx.typResolve(resolve_map));
    self.typ = .{
        .params = try ctx.typ_memo.save(params, ctx.gpa, ctx.arena),
        .ret_typ = try ctx.typ_memo.box(ret_typ, ctx.gpa, ctx.arena),
        .context = header.context,
    };
    log.debug("got fun ref {f}", .{self.typ});
    return .{
        .typ = .{ .fun = self.typ },
        .mutable = false,
    };
}
