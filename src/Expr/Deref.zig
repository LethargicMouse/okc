const Expr = @import("../Expr.zig");
const Codegen = @import("../Codegen.zig");
const Val = @import("../val.zig").Val;
const Location = @import("../Location.zig");
const Check = @import("../Check.zig");

expr: Expr,

pub fn genRef(self: @This(), ctx: *Codegen) !Val.Ref {
    const val = try self.expr.gen(ctx);
    return .{
        .inner_typ = val.typ.ptr.typ.*,
        .val = val.bare,
    };
}

pub fn gen(self: @This(), ctx: *Codegen) !Val.Typed {
    const ref = try self.genRef(ctx);
    return ref.loadTypVal(ctx);
}

pub fn check(self: *@This(), location: Location, ctx: Check.Fun) !Expr.Info {
    const info = try self.expr.check(.{}, ctx);
    const norm = info.typ.normalise();
    const err = Expr.Info{
        .typ = .err,
        .mutable = true,
    };
    switch (norm) {
        .ptr => |ptr| {
            return .{
                .typ = ptr.typ.*,
                .mutable = ptr.mutable,
            };
        },
        .err => return err,
        .lazy => unreachable,
        else => {
            ctx.s.failer.fail(location, "cannot dereference type `{f}`", .{info.typ});
            return err;
        },
    }
}
