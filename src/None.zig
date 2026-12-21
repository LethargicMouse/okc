const Codegen = @import("Codegen.zig");
const Val = @import("val.zig").Val;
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

pub fn gen(self: None, ctx: *Codegen) Codegen.Error!Val.Typed {
    var typ = try self.typ.solve();
    typ = try self.typ.resolve(ctx.resolve_map);
    var res = Val.Typed{ .typ = .{ .maybe = .{ .typ = try typ.box() } }, .b = .undef };
    try res.genIV(.{ .typ = .{ .prime = .bool }, .b = .{ .int = 0 } }, 0, ctx);
    return res;
}
