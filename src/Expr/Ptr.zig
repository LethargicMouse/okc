const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const Expr = @import("../Expr.zig");
const Failer = @import("../Failer.zig");
const Item = @import("../Item.zig");
const Location = @import("../Location.zig");
const Module = @import("../Module.zig");
const Stmt = @import("../Stmt.zig");
const Typ = @import("../typ.zig").Typ;
const Val = @import("../val.zig").Val;

expr: Expr,

pub fn gen(self: @This(), ctx: *Codegen) !Val.Typed {
    const ref = try self.expr.genRef(ctx);
    return ref.toPtrTypVal(ctx.arena);
}

pub fn check(self: *@This(), hint: Typ, ctx: Check.Fun) !Expr.Info {
    const mutable = if (hint == .ptr)
        hint.ptr.mutable
    else if (hint == .slice)
        hint.slice.mutable
    else
        false;
    const info = try self.expr.check(.{ .mutable = mutable }, ctx);
    const ptr = try Typ.memo.box(info.typ, ctx.s.arena);
    return .{
        .typ = .{ .ptr = .{
            .typ = ptr,
            .mutable = info.mutable,
        } },
        .mutable = false,
    };
}
