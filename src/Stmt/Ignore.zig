const std = @import("std");

const Check = @import("../Check.zig");
const Expr = @import("../Expr.zig");
const Location = @import("../Location.zig");
const main = @import("../main.zig");
const Parser = @import("../Parser.zig");
const Stmt = @import("../Stmt.zig");

expr: Expr,

pub fn parseStmt(ctx: *Parser) Parser.Error!Stmt {
    const location = Location.get(ctx);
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

pub fn check(self: *@This(), location: Location, ctx: Check) main.Error!Stmt.ControlFlow {
    const info = try self.expr.check(.{}, ctx);
    if (info.typ.isVoid()) {
        ctx.s.failer.fail(location, "redundant ignore", .{});
        std.log.info("remove `_ =` before expr\n", .{});
    }
    return .cont;
}
