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

name: []const u8,
expr: Expr,
location: Location,

pub fn parse(ctx: *Parser) !@This() {
    const location = ctx.getLocation();
    const name = try ctx.parseName(.loud);
    try ctx.expect(.equ, .loud);
    const expr: Expr = try .parse(ctx, .loud);
    return .{
        .name = name,
        .expr = expr,
        .location = location,
    };
}

pub fn check(
    self: *@This(),
    struc_typ: Typ,
    decl_fields: std.StringHashMap(Item.TypDecl.Field.Info),
    resolve_map: std.StringHashMap(Typ),
    ctx: Check.Fun,
) !void {
    const f_decl = decl_fields.get(self.name) orelse {
        ctx.s.failer.noField(self.location, self.name, struc_typ);
        return;
    };
    const decl_typ = try f_decl.typ.resolve(.{
        .gpa = ctx.s.gpa,
        .arena = ctx.s.arena,
        .map = resolve_map,
    });
    const info = try self.expr.check(.{ .typ = decl_typ }, ctx);
    _ = info.typ.unify(decl_typ, self.expr.location, &ctx.s.failer);
}
