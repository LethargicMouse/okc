const std = @import("std");

const Check = @import("../Check.zig");
const Expr = @import("../Expr.zig");
const Typ = @import("../typ.zig").Typ;
const Val = @import("../val.zig").Val;

typ: Typ = .any,

const Undef = @This();

pub fn gen(self: Undef) Val.Typed {
    return .{ .typ = self.typ, .bare = .undef };
}

pub fn check(self: *Undef, hint: Typ, ctx: *Check) !Expr.Info {
    self.typ = try hint.solve(ctx.gpa, ctx.arena);
    return .{
        .typ = self.typ,
        .mutable = false,
    };
}
