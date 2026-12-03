const std = @import("std");

const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const Expr = @import("../Expr.zig");
const Item = @import("../Item.zig");
const Typ = @import("../typ.zig").Typ;
const Val = @import("../val.zig").Val;

// mutable cuz lazies that are returned by `fillFromHeader` point here
generics: []Typ,
typ: Typ.Fun,

const FunMeta = @This();

pub fn gen(self: FunMeta, fun_name: []const u8, ctx: *Codegen) !Val.Typed {
    const generics = try ctx.gpa.dupe(Typ, self.generics);
    defer ctx.gpa.free(generics);
    for (generics) |*typ| {
        typ.* = try typ.solve(ctx.gpa, ctx.arena);
        typ.* = try typ.resolve(.{
            .gpa = ctx.gpa,
            .arena = ctx.arena,
            .map = ctx.resolve_map,
        });
    }
    var name = Typ.Name{
        .name = fun_name,
        .generics = try Typ.memo.save(generics, ctx.arena),
    };
    if (ctx.module.items.get(fun_name).? == .ext_fun) {
        name.generics = &.{};
    }
    const typ: Typ = .{ .fun = self.typ };
    const solved = try typ.solve(ctx.gpa, ctx.arena);
    const resolved = try solved.resolve(.{
        .gpa = ctx.gpa,
        .arena = ctx.arena,
        .map = ctx.resolve_map,
    });
    try ctx.fun_queue.append(ctx.gpa, .{
        .module = ctx.module,
        .name = name,
        .fun = resolved.fun,
    });
    return .{
        .typ = solved,
        .bare = .{ .global = name },
    };
}

pub fn fillFromHeader(
    self: *FunMeta,
    header: *const Item.Fun.Header,
    ctx: Check,
) !Expr.Info {
    var resolve_map: std.StringHashMap(Typ) = .init(ctx.gpa);
    defer resolve_map.deinit();
    self.generics = try ctx.arena.allocator().alloc(Typ, header.generics.len);
    @memset(self.generics, .any);
    for (header.generics, self.generics[0..header.generics.len]) |generic, *typ| {
        try resolve_map.put(generic.name, .{ .lazy = .from(typ) });
    }
    const params = try ctx.gpa.alloc(Typ, header.params.len);
    defer ctx.gpa.free(params);
    for (header.params, params) |param, *target| {
        target.* = try param.typ.resolve(.{ .gpa = ctx.gpa, .arena = ctx.arena, .map = resolve_map });
    }
    const ret_typ = try header.ret_typ.resolve(.{ .gpa = ctx.gpa, .arena = ctx.arena, .map = resolve_map });
    self.typ = .{
        .params = try Typ.memo.save(params, ctx.arena),
        .ret_typ = try Typ.memo.box(ret_typ, ctx.arena),
        .context = header.context,
    };
    std.log.debug("got fun ref {f}", .{self.typ});
    return .{
        .typ = .{ .fun = self.typ },
        .mutable = false,
    };
}
