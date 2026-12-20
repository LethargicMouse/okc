const Expr = @import("../Expr.zig");
const ok = @import("../ok.zig");
const Error = ok.Error;
const Typ = @import("../typ.zig").Typ;
const Val = @import("../val.zig").Val;

typ: Typ = .any,

const Undef = @This();

pub fn gen(self: Undef) Val.Typed {
    return .{ .typ = self.typ, .b = .undef };
}

pub fn check(self: *Undef, hint: Typ) Error!Expr.Info {
    self.typ = try hint.solve();
    return .{
        .typ = self.typ,
        .mutable = false,
    };
}
