const Check = @import("Check.zig");
const Codegen = @import("Codegen.zig");
const Expr = @import("Expr.zig");
const ok = @import("ok.zig");
const Error = ok.Error;
const Parse = @import("Parse.zig");
const Stmt = @import("Stmt.zig");

const Assign = @This();
left: Expr,
expr: Expr,

pub fn parseStmtPostfix(ctx: Parse) Parse.Error!Stmt.Expr.Postfix {
    const expr = try parsePostfix(ctx);
    return .{ .assign = expr };
}

pub fn parsePostfix(ctx: Parse) Parse.Error!Expr {
    try Parse.expect(.equ, .quiet, ctx);
    return .parse(.loud, ctx);
}

pub fn gen(self: Assign, ctx: *Codegen) Codegen.Error!void {
    const ref = try self.left.genRef(ctx);
    var typ_val = try self.expr.gen(ctx);
    if (ref.inner_typ == .maybe and typ_val.typ != .maybe) {
        typ_val = try .maybe(typ_val.b, typ_val.typ, ctx);
    }
    try typ_val.store(ref.val, ctx);
}

pub fn check(self: *Assign, ctx: Check) Error!void {
    const left = try self.left.check(.{ .mutable = true }, ctx);
    if (!left.mutable) {
        ctx.s.failer.notMut(self.left.location);
    }
    const info = try self.expr.check(.{ .typ = left.typ }, ctx);
    _ = info.typ.unify(left.typ, self.expr.location, &ctx.s.failer);
}
