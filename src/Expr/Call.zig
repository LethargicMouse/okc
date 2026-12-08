const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const Expr = @import("../Expr.zig");
const Parser = @import("../Parser.zig");
const Typ = @import("../typ.zig").Typ;
const Val = @import("../val.zig").Val;
pub const Context = @import("Call/Context.zig");
pub const Postfix = @import("Call/Postfix.zig");

expr: Expr,
postfix: Postfix,

const Call = @This();

pub fn parsePostfix(ctx: *Parser) Parser.Error!Expr.Postfix {
    const call: Postfix = try .parse(ctx);
    return .{ .kind = .{ .call = call }, .location = ctx.tmp_location };
}

pub fn check(self: *Call, hint: Typ, ctx: Check.Fun) Check.Error!Expr.Info {
    const callee = try self.expr.check(.{}, ctx);
    return self.postfix.apply(null, callee.typ).check(hint, self.expr.location, ctx);
}

pub fn gen(self: Call, ctx: *Codegen) Codegen.Error!Val.Typed {
    const callee = try self.expr.gen(ctx);
    return self.postfix.gen(callee, null, ctx);
}
