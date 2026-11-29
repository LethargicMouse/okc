const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const Expr = @import("../Expr.zig");
const Failer = @import("../Failer.zig");
const Item = @import("../Item.zig");
const Location = @import("../Location.zig");
const Module = @import("../Module.zig");
const Parser = @import("../Parser.zig");
const Stmt = @import("../Stmt.zig");
const Typ = @import("../typ.zig").Typ;
const Val = @import("../val.zig").Val;

typ: Typ,

pub fn parseExpr(ctx: *Parser) !Expr {
    const start = ctx.getLocation();
    try ctx.expect(.sizeof, .quiet);
    try ctx.expect(.les, .loud);
    const typ: Typ = try .parse(ctx);
    const end = ctx.getLocation();
    try ctx.expect(.mor, .loud);
    return .{
        .location = start.combine(end),
        .kind = .{ .sizeof = .{ .typ = typ } },
    };
}

pub fn gen(self: @This(), ctx: *Codegen) !Val.Typed {
    const resolved = try self.typ.resolve(.{
        .gpa = ctx.gpa,
        .arena = ctx.arena,
        .map = ctx.resolve_map,
    });
    const layout = try resolved.getLayout(ctx);
    return .{
        .typ = .{ .prime = .u64 },
        .bare = .{ .int = layout.size },
    };
}

pub fn check(self: *@This(), ctx: *Check) !Expr.Info {
    self.typ = try self.typ.check(ctx);
    return .{
        .typ = .{ .prime = .u64 },
        .mutable = false,
    };
}
