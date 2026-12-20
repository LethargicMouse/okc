const Check = @import("../Check.zig");
const Expr = @import("../Expr.zig");
const Location = @import("../Location.zig");
const ok = @import("../ok.zig");
const Error = ok.Error;
const Typ = @import("../typ.zig").Typ;

typ: Typ = .any,

const Null = @This();

pub fn check(self: *Null, hint: Typ, location: Location, ctx: Check) Error!Expr.Info {
    if (hint == .maybe) {
        self.typ = try hint.maybe.typ.solve();
    } else {
        ctx.s.failer.cannotInfer(location, .any);
        self.typ = .err;
    }
    return .{
        .typ = .{ .maybe = .{ .typ = try ctx.typ_memo.box(self.typ) } },
        .mutable = false,
    };
}
