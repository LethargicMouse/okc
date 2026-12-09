const std = @import("std");

const main = @import("../main.zig");
const Binary = @import("../Binary.zig");
const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const Expr = @import("../Expr.zig");
const Parser = @import("../Parser.zig");
const Stmt = @import("../Stmt.zig");

left: Expr,
kind: Binary.Kind,
right: Expr,

pub fn parsePostfix(ctx: *Parser) Parser.Error!Stmt.Expr.Postfix {
    const kind: Binary.Kind = try .parseOpAssign(ctx);
    try ctx.expect(.equ, .quiet);
    const expr: Expr = try .parse(ctx, .loud);
    return .{ .op_assign = .{
        .kind = kind,
        .expr = expr,
    } };
}

pub fn gen(self: @This(), ctx: *Codegen) Codegen.Error!void {
    const vari = try self.left.genRef(ctx);
    const typ_val = try Binary.gen(.{
        .left = self.left,
        .kind = self.kind,
        .right = self.right,
    }, ctx);
    try typ_val.store(vari.val, ctx);
}

pub fn check(self: *@This(), ctx: Check) main.Error!Stmt.ControlFlow {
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
    kind: Binary.Kind,
    expr: Expr,
};
