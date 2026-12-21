const Expr = @import("Expr.zig");
const ok = @import("ok.zig");
const Error = ok.Error;
const Typ = @import("typ.zig").Typ;

typ: Typ = .any,

const None = @This();

pub fn check(self: *None) Error!Expr.Info {
    return .{
        .typ = .{ .maybe = .{ .typ = try Typ.box(.{ .lazy = .from(&self.typ) }) } },
        .mutable = false,
    };
}
