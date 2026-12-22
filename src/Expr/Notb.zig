const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const Expr = @import("../Expr.zig");
const Val = @import("../val.zig").Val;
const ok = @import("../ok.zig");
const Error = ok.Error;

const Notb = @This();
expr: Expr,

pub fn gen(self: Notb, ctx: *Codegen) Codegen.Error!Val.Typed {
    const typ_val = try self.expr.gen(ctx);
    const tmp = ctx.counter.next();
    try ctx.buffer.print(ok.gpa, "\n  %t{d} = xor {f}, -1", .{ tmp, typ_val });
    return .{
        .typ = typ_val.typ,
        .b = .{ .tmp = tmp },
    };
}

pub fn check(self: *Notb, ctx: Check) Error!Expr.Info {
    var info = try self.expr.check(.{}, ctx);
    if (!info.typ.isNumber()) {
        ctx.s.failer.wrongTyp(self.expr.location, .int, info.typ);
        info.typ = .err;
    }
    return .{
        .typ = info.typ,
        .mutable = false,
    };
}
