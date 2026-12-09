const Check = @import("../Check.zig");
const Expr = @import("../Expr.zig");
const main = @import("../main.zig");
const Typ = @import("../typ.zig").Typ;
const Val = @import("../val.zig").Val;

typ: Typ = .any,

const Undef = @This();

pub fn gen(self: Undef) Val.Typed {
    return .{ .typ = self.typ, .bare = .undef };
}

pub fn check(self: *Undef, hint: Typ, ctx: Check) main.Error!Expr.Info {
    self.typ = try hint.solve(ctx.typUpdate());
    return .{
        .typ = self.typ,
        .mutable = false,
    };
}
