const std = @import("std");
const log = std.log;
const StringHashMap = std.StringHashMapUnmanaged;

const Check = @import("Check.zig");
const Codegen = @import("Codegen.zig");
const Expr = @import("Expr.zig");
const Header = @import("Header.zig");
const ok = @import("ok.zig");
const Error = ok.Error;
const Typ = @import("typ.zig").Typ;
const Val = @import("val.zig").Val;

// mutable cuz lazies that are returned by `fillFromHeader` point here
generics: []Typ,
typ: Typ.Fun,

const FunPtr = @This();

pub fn gen(self: FunPtr, fun_name: []const u8, ctx: *Codegen) Codegen.Error!Val.Typed {
    const generics = try ok.gpa.dupe(Typ, self.generics);
    defer ok.gpa.free(generics);
    for (generics) |*typ| {
        typ.* = try typ.solve();
        typ.* = try typ.resolve(ctx.resolve_map);
    }
    var name = Typ.Name{ .name = fun_name, .generics = try ok.typ_memo.save(generics) };
    if (ctx.module.items.get(fun_name).? == .ext_fun) name.generics = &.{};
    const typ: Typ = .{ .fun = self.typ };
    const solved = try typ.solve();
    const resolved = try solved.resolve(ctx.resolve_map);
    try ctx.fun_queue.append(ok.gpa, .{
        .module = ctx.module,
        .name = name,
        .fun = resolved.fun,
    });
    return .{
        .typ = solved,
        .b = .{ .global = name },
    };
}

pub fn check(self: *FunPtr, header: *const Header, ctx: Check) Error!Expr.Info {
    var map = StringHashMap(Typ).empty;
    defer map.deinit(ok.gpa);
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
