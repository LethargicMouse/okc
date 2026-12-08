const Call = @import("../Call.zig");
const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const Expr = @import("../Expr.zig");
const Typ = @import("../typ.zig").Typ;
const Val = @import("../val.zig").Val;

expr: Expr,
call: Call,

pub fn check(self: *Expr.Call, hint: Typ, ctx: Check) Check.Error!Expr.Info {
    const callee = try self.expr.check(.{}, ctx);
    return self.call.apply(null, callee.typ).check(hint, self.expr.location, ctx);
}

pub fn gen(self: Expr.Call, ctx: *Codegen) Codegen.Error!Val.Typed {
    const callee = try self.expr.gen(ctx);
    return self.call.gen(callee, null, ctx);
}
