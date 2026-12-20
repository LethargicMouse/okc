const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const Expr = @import("../Expr.zig");
const Typ = @import("../typ.zig").Typ;
const Val = @import("../val.zig").Val;
const ok = @import("../ok.zig");
const Error = ok.Error;

expr: Expr,

pub fn gen(self: @This(), ctx: *Codegen) Codegen.Error!Val.Typed {
    const ref = try self.expr.genRef(ctx);
    return ref.toPtrTypVal();
}

pub fn check(self: *@This(), hint: Typ, ctx: Check) Error!Expr.Info {
    const mutable = if (hint == .ptr)
        hint.ptr.mutable
    else if (hint == .slice)
        hint.slice.mutable
    else
        false;
    const info = try self.expr.check(.{ .mutable = mutable }, ctx);
    const ptr = try ctx.typ_memo.box(info.typ);
    return .{
        .typ = .{ .ptr = .{
            .typ = ptr,
            .mutable = info.mutable,
        } },
        .mutable = false,
    };
}
