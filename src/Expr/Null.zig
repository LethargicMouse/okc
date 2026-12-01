const Check = @import("../Check.zig");
const Expr = @import("../Expr.zig");
const Location = @import("../Location.zig");
const Typ = @import("../typ.zig").Typ;

typ: Typ = .any,

const Null = @This();

pub fn check(self: *Null, hint: Typ, location: Location, ctx: Check) !Expr.Info {
    if (hint == .maybe) {
        self.typ = try hint.maybe.typ.solve(ctx.gpa, ctx.arena);
    } else {
        ctx.s.failer.cannotInfer(location, .any);
        self.typ = .err;
    }
    return .{
        .typ = .{ .maybe = .{ .typ = try Typ.memo.box(self.typ, ctx.arena) } },
        .mutable = false,
    };
}
