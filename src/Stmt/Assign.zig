const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const Expr = @import("../Expr.zig");
const main = @import("../main.zig");
const Parser = @import("../Parser.zig");
const Stmt = @import("../Stmt.zig");

left: Expr,
expr: Expr,

pub fn parseStmtPostfix(ctx: *Parser) Parser.Error!Stmt.Expr.Postfix {
    const expr = try parsePostfix(ctx);
    return .{ .assign = expr };
}

pub fn parsePostfix(ctx: *Parser) Parser.Error!Expr {
    try ctx.expect(.equ, .quiet);
    return .parse(ctx, .loud);
}

pub fn gen(self: @This(), ctx: *Codegen) Codegen.Error!void {
    const vari = try self.left.genRef(ctx);
    const typ_val = try self.expr.gen(ctx);
    try typ_val.store(vari.val, ctx);
}

pub fn check(self: *@This(), ctx: Check) main.Error!Stmt.ControlFlow {
    const left = try self.left.check(.{ .mutable = true }, ctx);
    if (!left.mutable) {
        ctx.s.failer.notMut(self.left.location);
    }
    const info = try self.expr.check(.{ .typ = left.typ }, ctx);
    _ = info.typ.unify(left.typ, self.expr.location, &ctx.s.failer);
    return .cont;
}
