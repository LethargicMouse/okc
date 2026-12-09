const Binary = @import("../Binary.zig");
const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const Expr = @import("../Expr.zig");
const Location = @import("../Location.zig");
const Parser = @import("../Parser.zig");
const Subscript = @import("../Subscript.zig");
const Val = @import("../val.zig").Val;
const main = @import("../main.zig");

expr: Expr,
start: Expr,
end: Expr,

pub fn parsePostfix(ctx: *Parser) Parser.Error!Expr.Postfix {
    try ctx.expect(.bral, .quiet);
    const start: Expr = try .parse(ctx, .quiet);
    try ctx.expect(.dot2, .quiet);
    const end: Expr = try .parse(ctx, .loud);
    const location = Location.get(ctx);
    try ctx.expect(.brar, .loud);
    return .{
        .location = location,
        .kind = .{ .subslice = .{
            .start = start,
            .end = end,
        } },
    };
}

pub fn gen(self: @This(), ctx: *Codegen) Codegen.Error!Val.Typed {
    const ref = try self.expr.genRef(ctx);
    const start = try self.start.gen(ctx);
    const end = try self.end.gen(ctx);
    const ptr_ref = try Subscript.Llvm.gen(.{ .ref = ref, .index = start }, ctx);
    const ptr = try ptr_ref.toPtrTypVal(ctx);
    const len = try Binary.genOnVals(.sub, start.typ, end.bare, start.bare, ctx);
    var res = Val.Typed{
        .typ = .{ .slice = .{
            .typ = try ctx.typ_memo.box(ptr_ref.inner_typ, ctx.gpa, ctx.arena),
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

pub fn check(self: *@This(), location: Location, ctx: Check) main.Error!Expr.Info {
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
                    .typ = try ctx.typ_memo.box(.err, ctx.gpa, ctx.arena),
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
