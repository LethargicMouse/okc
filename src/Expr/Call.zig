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

pub fn parsePostfix(ctx: *Parser) !Expr.Postfix {
    const call: Postfix = try .parse(ctx);
    return .{
        .location = ctx.tmp_location,
        .kind = .{ .call = call },
    };
}

pub fn check(self: *Call, hint: Typ, ctx: Check.Fun) !Expr.Info {
    const callee = try self.expr.check(.{}, ctx);
    return self.postfix.check(.{
        .callee = callee.typ,
        .hint = hint,
        .location = self.expr.location,
        .mfirst = null,
    }, ctx);
}

pub fn gen(self: Call, ctx: *Codegen) !Val.Typed {
    const callee = try self.expr.gen(ctx);
    return self.postfix.gen(callee, null, ctx);
}
