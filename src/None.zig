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
    typ = try typ.resolve(ctx.resolve_map);
    return .maybe(null, typ, ctx);
}
