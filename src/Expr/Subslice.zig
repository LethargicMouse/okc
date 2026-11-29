const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const Expr = @import("../Expr.zig");
const Failer = @import("../Failer.zig");
const Item = @import("../Item.zig");
const Location = @import("../Location.zig");
const Module = @import("../Module.zig");
const Parser = @import("../Parser.zig");
const Stmt = @import("../Stmt.zig");
const Typ = @import("../typ.zig").Typ;
const Val = @import("../val.zig").Val;

expr: Expr,
start: Expr,
end: Expr,

pub fn parsePostfix(ctx: *Parser) !Expr.Postfix {
    try ctx.expect(.bral, .quiet);
    const start: Expr = try .parse(ctx, .quiet);
    try ctx.expect(.dot2, .quiet);
    const end: Expr = try .parse(ctx, .loud);
    const location = ctx.getLocation();
    try ctx.expect(.brar, .loud);
    return .{
        .location = location,
        .kind = .{ .subslice = .{
            .start = start,
            .end = end,
        } },
    };
}

pub fn gen(self: @This(), ctx: *Codegen) !Val.Typed {
    const ref = try self.expr.genRef(ctx);
    const start = try self.start.gen(ctx);
    const end = try self.end.gen(ctx);
    const ptr_ref = try Expr.Elem.genOnVals(ref, start, ctx);
    const ptr = try ptr_ref.toPtrTypVal(ctx.arena);
    const len = try Expr.Binary.genOnVals(.sub, start.typ, end.bare, start.bare, ctx);
    var res = Val.Typed{
        .typ = .{ .slice = .{
            .typ = try Typ.memo.box(ptr_ref.inner_typ, ctx.arena),
            .sized = true,
            .mutable = false,
        } },
        .bare = .undef,
    };
    try res.genIV(ptr, 0, ctx);
    try res.genIV(.{
        .typ = .{ .prime = .u64 },
        .bare = .{ .tmp = len },
    }, 1, ctx);
    return res;
}

pub fn check(self: *@This(), location: Location, ctx: Check.Fun) !Expr.Info {
    const info = try self.expr.check(.{}, ctx);
    const start = try self.start.check(.{}, ctx);
    _ = start.typ.unify(.{ .prime = .u64 }, self.start.location, &ctx.s.failer);
    const end = try self.end.check(.{}, ctx);
    _ = end.typ.unify(.{ .prime = .u64 }, self.end.location, &ctx.s.failer);
    switch (info.typ.normalise()) {
        .array => |array| return .{
            .typ = .{ .slice = .{
                .typ = array.typ,
                .sized = true,
                .mutable = info.mutable,
            } },
            .mutable = false,
        },
        .slice => return .{
            .typ = info.typ,
            .mutable = info.mutable,
        },
        else => |typ| {
            ctx.s.failer.fail(location, "cannot take slice of `{f}`", .{typ});
            return .{
                .typ = .{ .slice = .{
                    .typ = try Typ.memo.box(.err, ctx.s.arena),
                    .sized = true,
                    .mutable = true,
                } },
                .mutable = false,
            };
        },
    }
}

pub const Postfix = struct {
    start: Expr,
    end: Expr,
};
