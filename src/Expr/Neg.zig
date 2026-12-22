const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const Expr = @import("../Expr.zig");
const Typ = @import("../typ.zig").Typ;
const Val = @import("../val.zig").Val;
const ok = @import("../ok.zig");
const Error = ok.Error;

const Neg = @This();
expr: Expr,

pub fn gen(self: Neg, ctx: *Codegen) Codegen.Error!Val.Typed {
    const val = try self.expr.gen(ctx);
    const tmp = ctx.counter.next();
    try ctx.buffer.print(
        ok.gpa,
        "\n  %t{d} = sub {f} 0, {f}",
        .{ tmp, Typ.LLPrinter{ .typ = val.typ }, val.b },
    );
    return .{
        .typ = val.typ,
        .b = .{ .tmp = tmp },
    };
}

pub fn check(self: *Neg, ctx: Check) Error!Expr.Info {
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
