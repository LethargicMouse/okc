const std = @import("std");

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

left: Expr,
kind: Expr.Binary.Kind,
right: Expr,

pub fn parsePostfix(ctx: *Parser) !Stmt.Expr.Postfix {
    const kind: Expr.Binary.Kind = try .parseOpAssign(ctx);
    try ctx.expect(.equ, .quiet);
    const expr: Expr = try .parse(ctx, .loud);
    return .{ .op_assign = .{
        .kind = kind,
        .expr = expr,
    } };
}

pub fn gen(self: @This(), ctx: *Codegen) !void {
    const vari = try self.left.genRef(ctx);
    const typ_val = try Expr.Binary.gen(.{
        .left = self.left,
        .kind = self.kind,
        .right = self.right,
    }, ctx);
    try typ_val.store(vari.val, ctx);
}

pub fn check(self: *@This(), ctx: Check.Fun) !Stmt.ControlFlow {
    var left = try self.left.check(.{ .mutable = true }, ctx);
    if (!left.mutable) {
        ctx.s.failer.notMut(self.left.location);
    }
    std.debug.assert(self.kind.getClass() == .arith);
    if (!left.typ.isNumber()) {
        ctx.s.failer.wrongTyp(self.left.location, .int, left.typ);
        left.typ = .err;
    }
    const right = try self.right.check(.{}, ctx);
    _ = right.typ.unify(left.typ, self.right.location, &ctx.s.failer);
    return .cont;
}

pub const Postfix = struct {
    kind: Expr.Binary.Kind,
    expr: Expr,
};
