const std = @import("std");
const StringHashMap = std.StringHashMapUnmanaged;

const parseName = Parse.parseName;
const Check = @import("../../Check.zig");
const Expr = @import("../../Expr.zig");
const Location = @import("../../Location.zig");
const ok = @import("../../ok.zig");
const Error = ok.Error;
const Parse = @import("../../Parse.zig");
const TypDecl = @import("../../TypDecl.zig");
const Typ = @import("../../typ.zig").Typ;

name: []const u8,
expr: Expr,
location: Location,

const Field = @This();

pub fn parse(ctx: Parse) Parse.Error!Field {
    const location = Location.get(ctx);
    const name = try parseName(.loud, ctx);
    try Parse.expect(.equ, .loud, ctx);
    const expr: Expr = try .parse(.loud, ctx);
    return .{
        .name = name,
        .expr = expr,
        .location = location,
    };
}

pub fn check(
    self: *Field,
    struc_typ: Typ,
    decl_fields: StringHashMap(TypDecl.Field.Info),
    map: StringHashMap(Typ),
    ctx: Check,
) Error!void {
    const f_decl = decl_fields.get(self.name) orelse {
        ctx.s.failer.noField(self.location, self.name, struc_typ);
        return;
    };
    const decl_typ = try f_decl.typ.resolve(map);
    const info = try self.expr.check(.{ .typ = decl_typ }, ctx);
    _ = info.typ.unify(decl_typ, self.expr.location, &ctx.s.failer);
}
