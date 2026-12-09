const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const Expr = @import("../Expr.zig");
const Location = @import("../Location.zig");
const main = @import("../main.zig");
const Parse = @import("../Parse.zig");
const Typ = @import("../typ.zig").Typ;
const Val = @import("../val.zig").Val;

typ: Typ,

pub fn parseExpr(ctx: Parse) Parse.Error!Expr {
    const start = Location.get(ctx);
    try Parse.expect(.sizeof, .quiet, ctx);
    try Parse.expect(.les, .loud, ctx);
    const typ: Typ = try .parse(ctx);
    const end = Location.get(ctx);
    try Parse.expect(.mor, .loud, ctx);
    return .{
        .location = start.combine(end),
        .kind = .{ .sizeof = .{ .typ = typ } },
    };
}

pub fn gen(self: @This(), ctx: *Codegen) Codegen.Error!Val.Typed {
    const resolved = try self.typ.resolve(ctx.typResolve(ctx.resolve_map));
    const layout = try resolved.getLayout(ctx);
    return .{
        .typ = .{ .prime = .u64 },
        .bare = .{ .int = layout.size },
    };
}

pub fn check(self: *@This(), ctx: Check) main.Error!Expr.Info {
    self.typ = try self.typ.check(ctx);
    return .{
        .typ = .{ .prime = .u64 },
        .mutable = false,
    };
}
