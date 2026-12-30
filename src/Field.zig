const std = @import("std");
const log = std.log;
const mem = std.mem;

const Assign = @import("Assign.zig");
const Codegen = @import("Codegen.zig");
const Expr = @import("Expr.zig");
const Name = @import("Name.zig");
const Parse = @import("Parse.zig");
const Typ = @import("typ.zig").Typ;
const TypDecl = @import("TypDecl.zig");

const Field = @This();
name: Name,
typ: Typ,
default: ?Expr,
used: bool = false,

pub const Mono = struct {
    id: u32,
    typ: Typ,

    pub fn get(typ: Typ, name: []const u8, ctx: *Codegen) Codegen.Error!Mono {
        log.debug("get field `{s}` of `{f}`", .{ name, typ });
        if (typ == .id) {
            try TypDecl.genById(typ.id, ctx);
            const decl = ctx.typ_decls.get(typ.id).?;
            const id = decl.field_ids[decl.b.fmap.get(name).?];
            return .{ .typ = decl.field_typs[id], .id = id };
        } else if (mem.eql(u8, name, "ptr")) {
            return .{ .typ = .{ .slice = .{
                .typ = typ.slice.typ,
                .mutable = typ.slice.mutable,
                .sized = false,
            } }, .id = 0 };
        } else return .{ .typ = .{ .prime = .u64 }, .id = 1 };
    }
};

pub fn parse(ctx: Parse) Parse.Error!Field {
    const name = try Name.parse(.loud, ctx);
    try Parse.expect(.colon, .loud, ctx);
    const typ: Typ = try .parse(ctx);
    const default = try Parse.maybe(Assign.parsePostfix, .{}, ctx);
    return .{
        .name = name,
        .typ = typ,
        .default = default,
    };
}
