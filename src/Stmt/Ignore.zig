const std = @import("std");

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

expr: Expr,

pub fn parseStmt(ctx: *Parser) !Stmt {
    const location = ctx.getLocation();
    try ctx.expect(.wild, .quiet);
    try ctx.expect(.equ, .loud);
    const expr: Expr = try .parse(ctx, .loud);
    try ctx.expect(.semi, .loud);
    return .{
        .location = location,
        .kind = .{ .ignore = .{
            .expr = expr,
        } },
    };
}

pub fn check(self: *@This(), location: Location, ctx: Check.Fun) !Stmt.ControlFlow {
    const info = try self.expr.check(.{}, ctx);
    if (info.typ.isVoid()) {
        ctx.s.failer.fail(location, "redundant ignore", .{});
        std.log.info("remove `_ =` before expr\n", .{});
    }
    return .cont;
}
